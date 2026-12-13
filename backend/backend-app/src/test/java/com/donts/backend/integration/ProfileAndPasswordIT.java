package com.donts.backend.integration;

import static org.assertj.core.api.Assertions.assertThat;

import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.Base64;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.testcontainers.junit.jupiter.Testcontainers;
import tools.jackson.databind.JsonNode;

@Testcontainers
class ProfileAndPasswordIT extends BackendTestSupport {
  private static final byte[] PNG_1X1 =
      Base64.getDecoder()
          .decode(
              "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=");

  @Test
  void updatesAndClearsProfileWithOwnedImageValidationAndPreservesAssetBytes() throws Exception {
    String token = login("features@example.test");
    String otherToken = login("alice@example.test");

    // 1. 初始 /auth/me 显式包含 email, displayName=null, avatarAssetId=null, createdAt
    JsonNode initialMe = responseData(request("GET", "/api/v1/auth/me", token, null));
    assertThat(initialMe.get("email").asString()).isEqualTo("features@example.test");
    assertThat(initialMe.has("username")).isFalse();
    assertThat(initialMe.has("displayName")).isTrue();
    assertThat(initialMe.get("displayName").isNull()).isTrue();
    assertThat(initialMe.has("avatarAssetId")).isTrue();
    assertThat(initialMe.get("avatarAssetId").isNull()).isTrue();
    assertThat(Instant.parse(initialMe.get("createdAt").asString())).isNotNull();

    // 2. 上传本人图片并更新个人资料
    JsonNode pngAsset = uploadAsset(token, "avatar.png", "image/png", PNG_1X1);
    String pngId = pngAsset.get("id").asString();
    HttpResponse<String> updated =
        request(
            "PATCH",
            "/api/v1/auth/me",
            token,
            Map.of("displayName", "  工作区用户名  ", "avatarAssetId", pngId));
    assertThat(updated.statusCode()).isEqualTo(200);
    assertThat(updated.headers().firstValue("cache-control")).contains("no-store");
    JsonNode updatedUser = responseData(updated);
    assertThat(updatedUser.get("displayName").asString()).isEqualTo("工作区用户名");
    assertThat(updatedUser.get("avatarAssetId").asString()).isEqualTo(pngId);
    assertThat(updatedUser.get("createdAt").asString())
        .isEqualTo(initialMe.get("createdAt").asString());

    // 重新登录也能读到最新个人资料
    String freshToken = login("features@example.test");
    JsonNode reFetched = responseData(request("GET", "/api/v1/auth/me", freshToken, null));
    assertThat(reFetched.get("displayName").asString()).isEqualTo("工作区用户名");
    assertThat(reFetched.get("avatarAssetId").asString()).isEqualTo(pngId);

    // 3. 拒绝非图片附件（400）与他人/不存在附件（404）
    JsonNode textAsset =
        uploadAsset(token, "note.txt", "text/plain", "hello".getBytes(StandardCharsets.UTF_8));
    assertThat(
            request(
                    "PATCH",
                    "/api/v1/auth/me",
                    token,
                    Map.of("avatarAssetId", textAsset.get("id").asString()))
                .statusCode())
        .isEqualTo(400);

    JsonNode otherAsset = uploadAsset(otherToken, "other.png", "image/png", PNG_1X1);
    assertThat(
            request(
                    "PATCH",
                    "/api/v1/auth/me",
                    token,
                    Map.of("avatarAssetId", otherAsset.get("id").asString()))
                .statusCode())
        .isEqualTo(404);
    assertThat(
            request(
                    "PATCH",
                    "/api/v1/auth/me",
                    token,
                    Map.of("avatarAssetId", UUID.randomUUID().toString()))
                .statusCode())
        .isEqualTo(404);

    // 4. 仅更新昵称（省略 avatarAssetId）应保留既有头像
    JsonNode onlyName =
        responseData(request("PATCH", "/api/v1/auth/me", token, Map.of("displayName", "新昵称")));
    assertThat(onlyName.get("displayName").asString()).isEqualTo("新昵称");
    assertThat(onlyName.get("avatarAssetId").asString()).isEqualTo(pngId);

    // 5. 显式传 null 清空昵称与头像引用，但底层不可变 S3 字节仍可下载
    Map<String, Object> clearPayload = new LinkedHashMap<>();
    clearPayload.put("displayName", null);
    clearPayload.put("avatarAssetId", null);
    JsonNode cleared = responseData(request("PATCH", "/api/v1/auth/me", token, clearPayload));
    assertThat(cleared.get("displayName").isNull()).isTrue();
    assertThat(cleared.get("avatarAssetId").isNull()).isTrue();
    HttpResponse<byte[]> downloaded =
        HTTP.send(
            buildRequest("GET", "/api/v1/assets/" + pngId + "/content", token, null),
            HttpResponse.BodyHandlers.ofByteArray());
    assertThat(downloaded.statusCode()).isEqualTo(200);
    assertThat(downloaded.body()).isEqualTo(PNG_1X1);
  }

  @Test
  void changingPasswordKeepsCurrentSessionAndRevokesAllOtherBrowserAndDeviceSessions()
      throws Exception {
    // 非法邮箱登录返 400 invalid_input
    HttpResponse<String> invalidEmailLogin =
        request(
            "POST",
            "/api/v1/auth/login",
            null,
            Map.of("email", "not-an-email", "password", TEST_PASSWORD));
    assertThat(invalidEmailLogin.statusCode()).isEqualTo(400);
    assertThat(JSON.readTree(invalidEmailLogin.body()).get("code").asString())
        .isEqualTo("invalid_input");

    String browserA = login("outsider@example.test");
    String browserB = login("outsider@example.test");

    // 签发设备会话 C
    JsonNode grant =
        responseData(
            request("POST", "/api/v1/auth/device/authorize", null, Map.of("displayName", "测试设备")));
    assertThat(
            request(
                    "POST",
                    "/api/v1/auth/device/decision",
                    browserA,
                    Map.of("userCode", grant.get("userCode").asString(), "decision", "allow"))
                .statusCode())
        .isEqualTo(200);
    String deviceC =
        responseData(
                request(
                    "POST",
                    "/api/v1/auth/device/token",
                    null,
                    Map.of("deviceCode", grant.get("deviceCode").asString())))
            .get("token")
            .asString();

    // 1. 当前密码错误返 401 invalid_credentials，且不吊销当前会话 browserA
    HttpResponse<String> wrongCurrent =
        request(
            "POST",
            "/api/v1/auth/password",
            browserA,
            Map.of(
                "currentPassword", "wrong-current-password-2026",
                "newPassword", "new-strong-password-2026"));
    assertThat(wrongCurrent.statusCode()).isEqualTo(401);
    assertThat(JSON.readTree(wrongCurrent.body()).get("code").asString())
        .isEqualTo("invalid_credentials");
    assertThat(request("GET", "/api/v1/auth/me", browserA, null).statusCode()).isEqualTo(200);

    // 2. 改密成功返 200 data=null；browserA 保留，browserB 与 deviceC 立即失效
    String nextPassword = "updated-strong-password-2026";
    HttpResponse<String> changed =
        request(
            "POST",
            "/api/v1/auth/password",
            browserA,
            Map.of("currentPassword", TEST_PASSWORD, "newPassword", nextPassword));
    assertThat(changed.statusCode()).isEqualTo(200);
    assertThat(changed.headers().firstValue("cache-control")).contains("no-store");
    assertThat(responseData(changed).isNull()).isTrue();

    assertThat(request("GET", "/api/v1/auth/me", browserA, null).statusCode()).isEqualTo(200);
    assertThat(request("GET", "/api/v1/auth/me", browserB, null).statusCode()).isEqualTo(401);
    assertThat(request("GET", "/api/v1/auth/me", deviceC, null).statusCode()).isEqualTo(401);

    // 设备列表中 deviceC 已标记 revokedAt
    JsonNode devices = responseData(request("GET", "/api/v1/auth/devices", browserA, null));
    assertThat(devices.get("items").get(0).get("revokedAt").isString()).isTrue();

    // 3. 旧密码不能登录，新密码可以登录
    HttpResponse<String> wrongPassword =
        request(
            "POST",
            "/api/v1/auth/login",
            null,
            Map.of("email", "outsider@example.test", "password", TEST_PASSWORD));
    assertThat(wrongPassword.statusCode()).isEqualTo(401);
    JsonNode wrongBody = JSON.readTree(wrongPassword.body());
    assertThat(wrongBody.get("code").asString()).isEqualTo("invalid_credentials");
    assertThat(wrongBody.get("desc").asString()).isEqualTo("邮箱或密码错误");

    HttpResponse<String> relogin =
        request(
            "POST",
            "/api/v1/auth/login",
            null,
            Map.of("email", "outsider@example.test", "password", nextPassword));
    assertThat(relogin.statusCode()).isEqualTo(200);
    assertThat(
            request("GET", "/api/v1/auth/me", responseData(relogin).get("token").asString(), null)
                .statusCode())
        .isEqualTo(200);
  }
}
