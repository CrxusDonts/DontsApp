package com.donts.backend.agent.application.conversation.cloud.dto;

import com.donts.backend.agent.application.conversation.dto.WorkRefSummary;

/**
 * 会话内已登记的引用，携带会话级永久短句柄（如 {@code m1}/{@code d2}）。
 *
 * @param handle 会话内永久短句柄
 * @param summary 可读引用摘要
 */
public record IndexedWorkRef(String handle, WorkRefSummary summary) {}
