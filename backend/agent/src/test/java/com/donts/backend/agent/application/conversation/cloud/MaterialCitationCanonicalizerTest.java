package com.donts.backend.agent.application.conversation.cloud;

import static org.assertj.core.api.Assertions.assertThat;

import com.donts.backend.agent.application.task.port.StreamSink;
import com.donts.backend.agent.domain.task.model.WorkRefType;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.atomic.AtomicBoolean;
import org.junit.jupiter.api.Test;

class MaterialCitationCanonicalizerTest {
  private static final String UUID_1 = "51bec8fe-d019-4bc4-8aaf-c6620c96645c";
  private static final String UUID_14 = "d128b09b-239c-4943-9839-5a5b6d491a82";
  private static final String UUID_DOC = "3f2f3c41-9d2a-4c3f-a8c6-1234567890ab";
  private static final String UUID_CAP = "c8e12a90-4b7d-4e21-8f03-abcdef012345";

  @Test
  void canonicalizeMarkdownExpandsMaterialDocumentAndCaptureHandlesCaseInsensitively() {
    Map<String, String> handles =
        Map.of("m1", UUID_1, "m14", UUID_14, "d3", UUID_DOC, "c2", UUID_CAP);
    String markdown =
        """
        参考 [Codex 沙箱](dontsapp-material:m1)、[Jetson 报告](dontsapp-material:M14)、[架构文档](dontsapp-material:d3)、[大写文档](dontsapp-material:D3) 与 [收藏卡片](dontsapp-material:C2)。
        非材料对象 [产物](dontsapp-material:o1)、[提案](dontsapp-material:p2) 与 [任务](dontsapp-material:t4) 不应展开。
        行内代码示例：`[示例](dontsapp-material:m1)`、`[文档示例](dontsapp-material:d3)` 不应展开。
        未知句柄 [缺失](dontsapp-material:m99) 与 [未读文档](dontsapp-material:d9) 保持原样以便核验报错。

        ```markdown
        [代码块](dontsapp-material:m14)
        [代码块文档](dontsapp-material:d3)
        ```

        [ref]: dontsapp-material:m1
        [docref]: dontsapp-material:d3
        """;
    String actual =
        MaterialCitationCanonicalizer.canonicalizeMarkdown(markdown, handles::get, null);
    assertThat(actual)
        .contains("[Codex 沙箱](dontsapp-material:" + UUID_1 + ")")
        .contains("[Jetson 报告](dontsapp-material:" + UUID_14 + ")")
        .contains("[架构文档](dontsapp-material:" + UUID_DOC + ")")
        .contains("[大写文档](dontsapp-material:" + UUID_DOC + ")")
        .contains("[收藏卡片](dontsapp-material:" + UUID_CAP + ")")
        .contains("[产物](dontsapp-material:o1)")
        .contains("[提案](dontsapp-material:p2)")
        .contains("[任务](dontsapp-material:t4)")
        .contains("`[示例](dontsapp-material:m1)`")
        .contains("`[文档示例](dontsapp-material:d3)`")
        .contains("[缺失](dontsapp-material:m99)")
        .contains("[未读文档](dontsapp-material:d9)")
        .contains("[代码块](dontsapp-material:m14)")
        .contains("[代码块文档](dontsapp-material:d3)")
        .contains("[ref]: dontsapp-material:" + UUID_1)
        .contains("[docref]: dontsapp-material:" + UUID_DOC);
  }

  @Test
  void streamingRewriterHandlesSplitChunksForMaterialDocumentCaptureAndNonCitableHandles() {
    Map<String, String> handles =
        Map.of("m1", UUID_1, "m14", UUID_14, "d3", UUID_DOC, "c2", UUID_CAP);
    StringBuilder emitted = new StringBuilder();
    List<String> thinking = new ArrayList<>();
    AtomicBoolean boundaryCalled = new AtomicBoolean();
    StreamSink delegate =
        new StreamSink() {
          @Override
          public void accept(String text) {
            emitted.append(text);
          }

          @Override
          public void thinking(String text) {
            thinking.add(text);
          }

          @Override
          public void boundary() {
            boundaryCalled.set(true);
          }
        };

    CitationRewritingStreamSink sink =
        new CitationRewritingStreamSink(delegate, handles::get, null);
    sink.thinking("思考过程");
    sink.accept("这是一段普通正文。");
    assertThat(emitted.toString()).isEqualTo("这是一段普通正文。");

    // 跨 chunk 拆分 m14、d3、C2 以及非材料句柄 o1、d 开头的 UUID。
    sink.accept("详见 [博客](dontsapp-mat");
    sink.accept("erial:m1");
    sink.accept("4)、[文档](dontsapp-material:d");
    sink.accept("3)、[卡片](dontsapp-material:C");
    sink.accept("2)、[产物](dontsapp-material:o1) 与 [直连UUID](dontsapp-material:d128");
    sink.accept("b09b-239c-4943-9839-5a5b6d491a82) 及 ");
    sink.accept("[另一篇](dontsapp-material:m1");
    sink.boundary();

    assertThat(thinking).containsExactly("思考过程");
    assertThat(boundaryCalled).isTrue();
    assertThat(emitted.toString())
        .isEqualTo(
            "这是一段普通正文。详见 [博客](dontsapp-material:"
                + UUID_14
                + ")、[文档](dontsapp-material:"
                + UUID_DOC
                + ")、[卡片](dontsapp-material:"
                + UUID_CAP
                + ")、[产物](dontsapp-material:o1) 与 [直连UUID](dontsapp-material:"
                + UUID_14
                + ") 及 [另一篇](dontsapp-material:"
                + UUID_1);
  }

  @Test
  void streamingRewriterDoesNotStallNonCitableHandles() {
    StringBuilder emitted = new StringBuilder();
    StreamSink delegate =
        new StreamSink() {
          @Override
          public void accept(String text) {
            emitted.append(text);
          }

          @Override
          public void thinking(String text) {}

          @Override
          public void boundary() {}
        };
    CitationRewritingStreamSink sink =
        new CitationRewritingStreamSink(delegate, handle -> null, null);
    sink.accept("[产物](dontsapp-material:o1");
    assertThat(emitted.toString()).isEqualTo("[产物](dontsapp-material:o1");
    sink.accept(") [提案](dontsapp-material:p2");
    assertThat(emitted.toString())
        .isEqualTo("[产物](dontsapp-material:o1) [提案](dontsapp-material:p2");
    sink.accept(") [任务](dontsapp-material:t3");
    assertThat(emitted.toString())
        .isEqualTo(
            "[产物](dontsapp-material:o1) [提案](dontsapp-material:p2) [任务](dontsapp-material:t3");
  }

  @Test
  void workRefTypeClassifiesAllSixHandlePrefixesExhaustively() {
    assertThat(WorkRefType.fromHandle("m1")).contains(WorkRefType.MATERIAL);
    assertThat(WorkRefType.fromHandle("D3")).contains(WorkRefType.DOCUMENT);
    assertThat(WorkRefType.fromHandle("c12")).contains(WorkRefType.CAPTURE);
    assertThat(WorkRefType.fromHandle("o1")).contains(WorkRefType.OUTPUT);
    assertThat(WorkRefType.fromHandle("P9")).contains(WorkRefType.PROPOSAL);
    assertThat(WorkRefType.fromHandle("t2")).contains(WorkRefType.TASK);
    assertThat(WorkRefType.fromHandle("foo_bar")).isEmpty();
    assertThat(WorkRefType.fromHandle("d3-extra")).isEmpty();
    assertThat(WorkRefType.fromHandle(UUID_14)).isEmpty();

    assertThat(WorkRefType.MATERIAL.isCitableAsMaterial()).isTrue();
    assertThat(WorkRefType.DOCUMENT.isCitableAsMaterial()).isTrue();
    assertThat(WorkRefType.CAPTURE.isCitableAsMaterial()).isTrue();
    assertThat(WorkRefType.OUTPUT.isCitableAsMaterial()).isFalse();
    assertThat(WorkRefType.PROPOSAL.isCitableAsMaterial()).isFalse();
    assertThat(WorkRefType.TASK.isCitableAsMaterial()).isFalse();

    assertThat(WorkRefType.OUTPUT.isLinkableAsInlineRef()).isTrue();
    assertThat(WorkRefType.DOCUMENT.isLinkableAsInlineRef()).isTrue();
    assertThat(WorkRefType.CAPTURE.isLinkableAsInlineRef()).isTrue();
    assertThat(WorkRefType.MATERIAL.isLinkableAsInlineRef()).isFalse();
    assertThat(WorkRefType.PROPOSAL.isLinkableAsInlineRef()).isFalse();
    assertThat(WorkRefType.TASK.isLinkableAsInlineRef()).isFalse();
  }

  @Test
  void canonicalizeMarkdownExpandsInlineRefsAndSkipsCodeAndInvalidHandles() {
    Map<String, String> materials = Map.of("m1", UUID_1);
    Map<String, String> inlineRefs =
        Map.of(
            "o3", "output:task-7/out-99",
            "d2", "doc:" + UUID_DOC,
            "c5", "capture:" + UUID_CAP);
    String markdown =
        """
        已生成 [报告.html](dontsapp-ref:o3)、[大写产物](DONTSAPP-REF:O3)、[架构方案](dontsapp-ref:d2) 与 [灵感卡片](dontsapp-ref:C5)，依据 [论文](dontsapp-material:m1)。
        未登记 [缺失产物](dontsapp-ref:o99)、[缺失文档](dontsapp-ref:d88) 保持原样。
        非行内对象 [材料](dontsapp-ref:m1)、[提案](dontsapp-ref:p2)、[任务](dontsapp-ref:t4) 绝不展开。
        已展开链接 [直连](dontsapp-ref:output:task-7/out-99) 与带后缀 [非法](dontsapp-ref:o3-extra) 保持原样。
        行内代码 `[报告](dontsapp-ref:o3)` 与 ``[文档](dontsapp-ref:d2)`` 不应展开。

        ```markdown
        [代码块产物](dontsapp-ref:o3)
        [代码块文档](dontsapp-ref:d2)
        ```

        ~~~text
        [波浪线产物](dontsapp-ref:c5)
        ~~~
        """;

    String actual =
        MaterialCitationCanonicalizer.canonicalizeMarkdown(
            markdown, materials::get, inlineRefs::get);

    assertThat(actual)
        .contains("[报告.html](dontsapp-ref:output:task-7/out-99)")
        .contains("[大写产物](dontsapp-ref:output:task-7/out-99)")
        .contains("[架构方案](dontsapp-ref:doc:" + UUID_DOC + ")")
        .contains("[灵感卡片](dontsapp-ref:capture:" + UUID_CAP + ")")
        .contains("[论文](dontsapp-material:" + UUID_1 + ")")
        .contains("[缺失产物](dontsapp-ref:o99)")
        .contains("[缺失文档](dontsapp-ref:d88)")
        .contains("[材料](dontsapp-ref:m1)")
        .contains("[提案](dontsapp-ref:p2)")
        .contains("[任务](dontsapp-ref:t4)")
        .contains("[直连](dontsapp-ref:output:task-7/out-99)")
        .contains("[非法](dontsapp-ref:o3-extra)")
        .contains("`[报告](dontsapp-ref:o3)`")
        .contains("``[文档](dontsapp-ref:d2)``")
        .contains("[代码块产物](dontsapp-ref:o3)")
        .contains("[代码块文档](dontsapp-ref:d2)")
        .contains("[波浪线产物](dontsapp-ref:c5)");
  }

  @Test
  void streamingRewriterHandlesSplitChunksAndCodeSkippingForInlineRefs() {
    Map<String, String> materials = Map.of("m1", UUID_1);
    Map<String, String> inlineRefs =
        Map.of(
            "o12", "output:task-9/out-12",
            "d3", "doc:" + UUID_DOC,
            "c4", "capture:" + UUID_CAP);
    StringBuilder emitted = new StringBuilder();
    StreamSink delegate =
        new StreamSink() {
          @Override
          public void accept(String text) {
            emitted.append(text);
          }

          @Override
          public void thinking(String text) {}

          @Override
          public void boundary() {}
        };
    CitationRewritingStreamSink sink =
        new CitationRewritingStreamSink(delegate, materials::get, inlineRefs::get);

    // 1. 普通正文零滞留。
    sink.accept("请查看结果：");
    assertThat(emitted.toString()).isEqualTo("请查看结果：");

    // 2. 跨 chunk 切分协议前缀、大小写、数字位数与非目标后缀（防止切出末尾 d 误改）。
    sink.accept("[报告](dontsapp-r");
    sink.accept("ef:o1");
    sink.accept("2)、[文档](DONTSAPP-");
    sink.accept("REF:D3)、[卡片](dontsapp-ref:c");
    sink.accept("4)、[来源](dontsapp-material:m1)、[后缀](dontsapp-ref:o12");
    sink.accept("d");
    sink.accept("extra)、");

    // 3. 跨 chunk 行内反引号与围栏代码块均不展开。
    sink.accept("示例 `[不展开](dontsapp-ref:o1");
    sink.accept("2)`\n```md\n[围栏](dontsapp-ref:o12)\n```\n尾端 [收尾](dontsapp-ref:o12");
    sink.boundary();

    assertThat(emitted.toString())
        .isEqualTo(
            "请查看结果：[报告](dontsapp-ref:output:task-9/out-12)、[文档](dontsapp-ref:doc:"
                + UUID_DOC
                + ")、[卡片](dontsapp-ref:capture:"
                + UUID_CAP
                + ")、[来源](dontsapp-material:"
                + UUID_1
                + ")、[后缀](dontsapp-ref:o12dextra)、示例 `[不展开](dontsapp-ref:o12)`\n"
                + "```md\n[围栏](dontsapp-ref:o12)\n```\n"
                + "尾端 [收尾](dontsapp-ref:output:task-9/out-12");
  }

  @Test
  void streamingRewriterDoesNotStallNonInlineRefHandles() {
    StringBuilder emitted = new StringBuilder();
    StreamSink delegate =
        new StreamSink() {
          @Override
          public void accept(String text) {
            emitted.append(text);
          }

          @Override
          public void thinking(String text) {}

          @Override
          public void boundary() {}
        };
    CitationRewritingStreamSink sink =
        new CitationRewritingStreamSink(delegate, handle -> null, handle -> null);
    sink.accept("[材料](dontsapp-ref:m1");
    assertThat(emitted.toString()).isEqualTo("[材料](dontsapp-ref:m1");
    sink.accept(") [提案](dontsapp-ref:p2");
    assertThat(emitted.toString()).isEqualTo("[材料](dontsapp-ref:m1) [提案](dontsapp-ref:p2");
    sink.accept(") [任务](dontsapp-ref:t3");
    assertThat(emitted.toString())
        .isEqualTo("[材料](dontsapp-ref:m1) [提案](dontsapp-ref:p2) [任务](dontsapp-ref:t3");
  }
}
