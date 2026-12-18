package com.donts.backend.capture.infrastructure.persistence.subscription;

/** 未读预览和列表必须应用完全相同的范围。 */
interface SubscriptionEntryScopeSql {
  /** 条目别名为 e，来源别名为 s。 */
  String FILTERS =
      """
      WHERE e.owner_id = #{ownerId}
      <if test="scope.sourceId != null">AND s.id = #{scope.sourceId}</if>
      <if test="scope.groupId != null">AND s.group_id = #{scope.groupId}</if>
      <choose>
        <when test="scope.archived">AND NOT s.active</when>
        <when test="scope.view != 'starred'">AND s.active</when>
      </choose>
      <if test="scope.view == 'unread'">AND NOT e.is_read</if>
      <if test="scope.view == 'starred'">AND e.starred</if>
      <if test="scope.queryLikePattern() != null">
        AND (
          lower(e.title) LIKE #{scope.queryLikePattern()} ESCAPE '\\'
          OR lower(COALESCE(e.author, '')) LIKE #{scope.queryLikePattern()} ESCAPE '\\'
          OR lower(e.preview) LIKE #{scope.queryLikePattern()} ESCAPE '\\'
          OR lower(COALESCE(s.custom_title, s.title)) LIKE #{scope.queryLikePattern()} ESCAPE '\\'
        )
      </if>
      """;
}
