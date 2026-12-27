package com.donts.backend.agent.local.workspace;

import com.donts.backend.agent.domain.task.service.TextPage;
import com.donts.backend.agent.infrastructure.engine.context.BoundedToolOutput;
import com.donts.backend.common.json.JsonUtils;
import com.google.common.base.Utf8;
import java.io.IOException;
import java.nio.file.DirectoryIteratorException;
import java.nio.file.Path;
import java.nio.file.SecureDirectoryStream;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.Iterator;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Queue;
import java.util.Set;
import org.apache.commons.lang3.Strings;

/** 一次按目录广度优先的字面搜索。每层沿用 list_files 的排序和授权，内容沿用 read_file 的安全读取。 */
final class WorkspaceSearch {
  /**
   * 限制单次比较成本，并确保短片段能展示完整匹配。
   */
  static final int MAX_QUERY = 128;

  /**
   * 不递归展开依赖、构建和测试产物。
   */
  private static final Set<String> EXCLUDED =
      Set.of(
          "node_modules",
          "target",
          "dist",
          "build",
          "out",
          "coverage",
          "vendor",
          "pods",
          "deriveddata",
          "venv",
          "__pycache__",
          "build-cache");

  /**
   * 返回相对路径字段。
   */
  private static final String PATH = "path";

  /**
   * 当前任务的工作区授权。
   */
  private final WorkspaceFiles files;

  /**
   * 仅作为普通文字参与匹配。
   */
  private final String query;

  /**
   * 续读时跳过的命中数。
   */
  private final int offset;

  /**
   * 待扫描的可见目录。
   */
  private final Queue<Path> directories = new ArrayDeque<>();

  /**
   * 单页命中，文件名和正文行分别返回。
   */
  private final List<Map<String, Object>> matches = new ArrayList<>();

  /**
   * 限制元数据枚举总量，包括过滤项。
   */
  private int entriesLeft = 8192;

  /**
   * 限制所有文件的读取总字节数，二进制和解码失败也计入。
   */
  private int bytesLeft = 12 * 1024 * 1024;

  /**
   * 预留 JSON 外层字段，命中按实际序列化字节占用预算。
   */
  private int outputLeft = BoundedToolOutput.MAX_READ_BYTES - 512;

  /**
   * 已检查名称的普通文件数。
   */
  private int scanned;

  /**
   * 排除的目录、文件及未读取的正文数，避免报告具体的敏感名称。
   */
  private int skipped;

  /**
   * 本轮已发现的匹配数，用于按结果翻页。
   */
  private int found;

  /**
   * 扫描上限耗尽，需要用户缩小路径。
   */
  private boolean limited;

  /**
   * 已发现下一页的第一条命中。
   */
  private boolean more;

  WorkspaceSearch(WorkspaceFiles files, Object raw, int offset) {
    if (!(raw instanceof String text)
        || text.isBlank()
        || text.length() > MAX_QUERY
        || text.codePoints().anyMatch(Character::isISOControl)) {
      throw new IllegalArgumentException("搜索需要单行非空文本。");
    }
    this.files = files;
    this.query = text;
    this.offset = offset;
  }

  Map<String, Object> run(Path start) throws IOException {
    directories.add(start);
    int visited = 0;
    while (!directories.isEmpty() && !limited && !more) {
      if (++visited > 192 || entriesLeft == 0) {
        limited = true;
        break;
      }
      Path dir = directories.remove();
      try {
        scanDirectory(dir);
      } catch (IOException | DirectoryIteratorException unavailable) {
        if (dir.equals(start)) {
          throw unavailable;
        }
        skipped++;
      }
    }
    // 一个子目录不可访问可以跳过，但根工作区被替换时整批结果必须丢弃。
    files.verifyDirectory(null, files.getRootKey());
    Map<String, Object> result = new HashMap<>();
    result.put("matches", matches);
    result.put("scannedFiles", scanned);
    result.put("skipped", skipped);
    result.put("scanLimited", limited);
    result.put("truncated", more || limited);
    if (more) {
      result.put("nextOffset", offset + matches.size());
    }
    return result;
  }

  private void scanDirectory(Path dir) throws IOException {
    WorkspaceListing listing = files.listing(dir, entriesLeft);
    entriesLeft -= listing.visited();
    skipped += listing.visited() - listing.entries().size();
    try (SecureDirectoryStream<Path> parent = files.directory(dir)) {
      for (String name : listing.entries()) {
        files.requireActive();
        if (limited || more) {
          return;
        }
        try {
          Path child = WorkspaceFiles.relative(dir.resolve(name).normalize().toString(), false);
          if (name.endsWith("/")) {
            if (EXCLUDED.contains(child.getFileName().toString().toLowerCase(Locale.ROOT))) {
              skipped++;
            } else {
              directories.add(child);
            }
          } else {
            scanFile(parent, child);
          }
        } catch (IOException unavailable) {
          skipped++;
        }
      }
      limited |= listing.limited();
    }
  }

  private void scanFile(SecureDirectoryStream<Path> parent, Path path) throws IOException {
    if (scanned == 512) {
      limited = true;
      return;
    }
    scanned++;
    String name = path.getFileName().toString();
    if (Strings.CI.contains(name, query) && found++ >= offset) {
      accept(Map.of(PATH, path.toString(), "kind", "name"));
      if (more) {
        return;
      }
    }
    long size = WorkspaceFiles.attributes(parent, path.getFileName()).size();
    if (size > 256 * 1024) {
      skipped++;
      return;
    }
    if (size > bytesLeft) {
      limited = true;
      return;
    }

    // 按打开前大小扣减预算，若文件被换大则由读取层在分配前拒绝。
    bytesLeft -= (int) size;
    WorkspaceFile file = files.read(parent, path, (int) size);
    Iterator<String> lines = file.content().lines().iterator();
    for (int line = 1; !more && lines.hasNext(); line++) {
      if (line % 128 == 0) {
        files.requireActive();
      }
      String text = lines.next();
      int index = Strings.CI.indexOf(text, query);
      // 续读时只计数，避免重复构建前面各页的片段和结果对象。
      if (index >= 0 && found++ >= offset) {
        int from = Math.max(0, index - 40);
        if (from > 0 && Character.isLowSurrogate(text.charAt(from))) {
          from--;
        }
        TextPage page = TextPage.chars(text, from, 220);
        String snippet = (from > 0 ? "…" : "") + page.text() + (page.hasMore() ? "…" : "");
        accept(Map.of(PATH, path.toString(), "line", line, "snippet", snippet));
      }
    }
  }

  private void accept(Map<String, Object> match) {
    outputLeft -= Utf8.encodedLength(JsonUtils.toJson(match)) + 1;
    if (matches.size() == 40 || outputLeft < 0) {
      more = true;
    } else {
      matches.add(match);
    }
  }
}
