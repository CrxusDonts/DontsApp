package com.donts.backend.blog.application.dto;

/**
 * 公开博客标签统计视图，隔离接口层与领域仓储内部行结构。
 *
 * @param name 标签展示名称
 * @param slug 标签稳定路径别名
 * @param count 关联的已发布文章数量
 */
public record PublicBlogTagCount(String name, String slug, long count) {}
