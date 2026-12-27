package com.donts.backend.agent.local.workspace;

import java.util.List;

/**
 * 一层目录的受控枚举，隐私项只计入数量，不保留名称。
 *
 * @param entries 已按名称排序的可访问条目，目录以斜杠结尾
 * @param visited 已检查条目数，包括过滤掉的条目
 * @param limited 是否因扫描预算不足而未检查完整目录
 */
record WorkspaceListing(List<String> entries, int visited, boolean limited) {}
