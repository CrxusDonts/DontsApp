package com.donts.backend.blog.application.tag;

import com.donts.backend.blog.api.BlogManageApi.BlogTagView;
import com.donts.backend.blog.domain.model.PostMetadata.BlogTag;
import com.donts.backend.blog.domain.model.PublishingRules;
import com.donts.backend.blog.domain.tag.model.ManagementTag;
import com.donts.backend.common.digest.DigestUtils;
import com.donts.backend.common.dto.PageResult;
import java.text.Normalizer;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import lombok.RequiredArgsConstructor;
import org.apache.commons.lang3.StringUtils;
import org.springframework.stereotype.Component;

/**
 * 博客标签引用解析与稳定 slug 派生协作者。
 *
 * <p>调用方提供标签名但未显式指定 slug 时，优先按 NFKC 归一化匹配已有标签或别名以复用既有 slug； 未命中时对 ASCII 名称规范化，纯非 ASCII 名称则派生稳定的 {@code
 * tag-&lt;sha256前缀&gt;}。
 */
@Component
@RequiredArgsConstructor
public class BlogTagSlugResolver {
  /** 标签名称复用匹配时的最大查询页大小。 */
  private static final int TAG_LOOKUP_PAGE_SIZE = 50;

  /** 纯非 ASCII 标签名派生稳定 slug 的前缀。 */
  private static final String DERIVED_TAG_PREFIX = "tag-";

  /** 标签 slug 最大长度。 */
  private static final int MAX_SLUG_LENGTH = 100;

  /** 博客标签目录服务。 */
  private final PublishingTagService tagService;

  public List<BlogTag> resolveTags(String owner, List<BlogTagView> requested) {
    List<BlogTag> resolved = new ArrayList<>(requested.size());
    for (BlogTagView input : requested) {
      String name = PublishingRules.text(input.name(), 50, false).strip();
      String slug =
          StringUtils.isNotBlank(input.slug())
              ? PublishingRules.slug(input.slug().strip())
              : resolveOrDeriveTagSlug(owner, name);
      resolved.add(new BlogTag(name, slug));
    }
    return List.copyOf(resolved);
  }

  public String resolveOrDeriveTagSlug(String owner, String tagName) {
    String normalizedTarget = normalizeTagName(tagName);
    PageResult<ManagementTag> matches = tagService.list(owner, tagName, 1, TAG_LOOKUP_PAGE_SIZE);
    for (ManagementTag candidate : matches.items()) {
      if (matchesTagName(candidate, normalizedTarget)) {
        return candidate.slug();
      }
    }
    String ascii =
        Normalizer.normalize(tagName, Normalizer.Form.NFKC)
            .toLowerCase(Locale.ROOT)
            .replaceAll("[^a-z0-9]+", "-")
            .replaceAll("^-+|-+$", "");
    if (ascii.length() > MAX_SLUG_LENGTH) {
      ascii = ascii.substring(0, MAX_SLUG_LENGTH).replaceAll("-+$", "");
    }
    String slug =
        ascii.isEmpty()
            ? DERIVED_TAG_PREFIX + DigestUtils.sha256Hex(tagName).substring(0, 10)
            : ascii;
    return PublishingRules.slug(slug);
  }

  private static boolean matchesTagName(ManagementTag candidate, String normalizedTarget) {
    if (normalizeTagName(candidate.name()).equals(normalizedTarget)) {
      return true;
    }
    return candidate.names().stream()
        .anyMatch(alias -> normalizeTagName(alias).equals(normalizedTarget));
  }

  private static String normalizeTagName(String value) {
    return Normalizer.normalize(value, Normalizer.Form.NFKC).trim().toLowerCase(Locale.ROOT);
  }
}
