package com.donts.backend.capture.application;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import com.donts.backend.capture.application.dto.CaptureDetailView;
import com.donts.backend.capture.application.subscription.model.SubscriptionMaterial;
import com.donts.backend.capture.application.subscription.model.SubscriptionMaterial.SubscriptionMaterialBuilder;
import com.donts.backend.capture.support.InMemoryCaptureHarness;
import com.donts.backend.common.error.BusinessException;
import com.donts.backend.common.error.ErrorCode;
import org.junit.jupiter.api.Test;

class SubscriptionCollectionTest {
  private static final String OWNER = "00000000-0000-4000-8000-000000000099";
  private final InMemoryCaptureHarness harness = new InMemoryCaptureHarness();

  @Test
  void freezesOnlyServerSelectedBodyWithoutSchedulingAnotherRequest() {
    CaptureDetailView article = save(material().build());
    assertThat(article.snapshot().origin()).isEqualTo("server");
    assertThat(article.snapshot().siteName()).contains("工程手记", "订阅正文");
    assertThat(article.snapshot().readableMarkdown()).isEqualTo("来源里的内容");
    assertThat(article.snapshot().status()).isEqualTo("ready");
    CaptureDetailView extracted =
        save(material().contentKind("summary").contentSource("extracted").build());
    assertThat(extracted.snapshot().siteName()).contains("网页提取");
    assertThat(extracted.snapshot().readableMarkdown()).isEqualTo("提取的内容");
    assertThat(harness.workerSignal.snapshotSignals.get()).isZero();
    assertThat(harness.workerSignal.enrichmentSignals.get()).isEqualTo(2);
  }

  @Test
  void distinguishesBookmarkSummaryAndTextWithoutLink() {
    CaptureDetailView bookmark = save(material().contentKind("link").markdown("").build());
    assertThat(bookmark.kind()).isEqualTo("link");
    assertThat(bookmark.snapshot().status()).isEqualTo("pending");
    CaptureDetailView quote = save(material().contentKind("summary").build());
    assertThat(quote.kind()).isEqualTo("quote");
    assertThat(quote.rawText()).isEqualTo("来源里的内容");
    assertThat(quote.sourceUrl()).isEqualTo("https://example.org/post");
    assertThat(quote.snapshot().status()).isEqualTo("pending");
    CaptureDetailView note = save(material().url(null).build());
    assertThat(note.kind()).isEqualTo("note");
    assertThat(note.rawText()).isEqualTo("来源里的内容");
    assertThat(note.snapshot()).isNull();
    assertThat(save(material().url(null).markdown("https://example.org/ad").build()).kind())
        .isEqualTo("note");
  }

  @Test
  void requiresSelectionForOversizedContentAndRejectsArbitraryText() {
    String longText = "开头" + "中".repeat(120000) + "结尾";
    assertThatThrownBy(() -> save(material().markdown(longText).build()))
        .isInstanceOfSatisfying(
            BusinessException.class,
            e -> assertThat(e.getCode()).isEqualTo(ErrorCode.SUBSCRIPTION_EXCERPT_REQUIRED));
    assertThatThrownBy(() -> save(material().excerpt("伪造").build()))
        .isInstanceOf(BusinessException.class);
    assertThatThrownBy(
            () -> save(material().contentSource("extracted").extractedMarkdown(null).build()))
        .isInstanceOf(BusinessException.class);
    assertThat(save(material().markdown(longText).excerpt("结尾").build()).rawText()).isEqualTo("结尾");
  }

  private static SubscriptionMaterialBuilder material() {
    return SubscriptionMaterial.builder()
        .title("一次请求为什么执行了两遍？")
        .sourceTitle("工程手记")
        .author("作者")
        .url("https://example.org/post")
        .markdown("来源里的内容")
        .extractedMarkdown("提取的内容")
        .contentSource("feed")
        .contentKind("body");
  }

  private CaptureDetailView save(SubscriptionMaterial material) {
    String id = harness.commands.collectSubscription(OWNER, material);
    return harness.queries.get(OWNER, id);
  }
}
