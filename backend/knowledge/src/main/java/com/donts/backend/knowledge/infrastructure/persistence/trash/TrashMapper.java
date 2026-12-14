package com.donts.backend.knowledge.infrastructure.persistence.trash;

import com.donts.backend.knowledge.domain.document.model.Document;
import com.donts.backend.knowledge.domain.trash.model.TrashSummary;
import java.util.List;
import org.apache.ibatis.annotations.*;

@Mapper
public interface TrashMapper {
  @Select(
      """
      <script>
      SELECT id, owner_id, title, content::text AS content_json, revision, created_at, updated_at
      FROM knowledge_documents WHERE owner_id = #{ownerId} AND id = #{documentId}
      <choose>
        <when test="trashed">AND trashed_at IS NOT NULL</when>
        <otherwise>AND trashed_at IS NULL</otherwise>
      </choose>
      </script>
      """)
  TrashRow loadOwned(
      @Param("ownerId") String ownerId,
      @Param("documentId") String documentId,
      @Param("trashed") boolean trashed);

  @Select(
      """
      SELECT id, title, revision, trashed_at FROM knowledge_documents
      WHERE owner_id = #{ownerId} AND trashed_at IS NOT NULL
      ORDER BY trashed_at DESC, id ASC LIMIT #{limit}
      """)
  List<TrashSummary> listOwned(@Param("ownerId") String ownerId, @Param("limit") int limit);

  @Select(
      "SELECT count(*) FROM knowledge_documents WHERE owner_id = #{ownerId} AND trashed_at IS NOT NULL")
  long countOwned(@Param("ownerId") String ownerId);

  @Select(
      """
      SELECT id, title, revision, trashed_at FROM knowledge_documents
      WHERE owner_id = #{ownerId} AND trashed_at IS NOT NULL
      ORDER BY trashed_at DESC, id ASC LIMIT #{pageSize} OFFSET #{offset}
      """)
  List<TrashSummary> pageOwned(
      @Param("ownerId") String ownerId,
      @Param("pageSize") int pageSize,
      @Param("offset") long offset);

  @Update(
      """
      <script>
      UPDATE knowledge_documents SET revision = #{changed.revision}, updated_at = #{changed.updatedAt},
      trashed_at =
      <choose>
        <when test="restoring">NULL</when>
        <otherwise>#{changed.updatedAt}</otherwise>
      </choose>
      WHERE owner_id = #{changed.ownerId} AND id = #{changed.id} AND revision = #{expectedRevision}
      <choose>
        <when test="restoring">AND trashed_at IS NOT NULL</when>
        <otherwise>AND trashed_at IS NULL</otherwise>
      </choose>
      </script>
      """)
  int transition(
      @Param("changed") Document changed,
      @Param("expectedRevision") long expectedRevision,
      @Param("restoring") boolean restoring);

  @Delete(
      """
      <script>
      DELETE FROM knowledge_document_navigation
      WHERE owner_id = #{ownerId}
        AND (document_id = #{documentId}
          <if test="detachChildren">OR parent_id = #{documentId}</if>)
        AND favorited_at IS NULL AND visited_at IS NULL
      </script>
      """)
  int deleteEmptyNavigation(
      @Param("ownerId") String ownerId,
      @Param("documentId") String documentId,
      @Param("detachChildren") boolean detachChildren);

  @Update(
      """
      <script>
      UPDATE knowledge_document_navigation
      SET parent_id = NULL, "position" = NULL
      WHERE owner_id = #{ownerId}
        AND (document_id = #{documentId}
          <if test="detachChildren">OR parent_id = #{documentId}</if>)
      </script>
      """)
  int clearNavigation(
      @Param("ownerId") String ownerId,
      @Param("documentId") String documentId,
      @Param("detachChildren") boolean detachChildren);

  @Delete(
      "DELETE FROM knowledge_document_version_assets WHERE owner_id = #{ownerId} AND document_id ="
          + " #{documentId}")
  int deleteDocumentVersionAssets(
      @Param("ownerId") String ownerId, @Param("documentId") String documentId);

  @Delete(
      "DELETE FROM knowledge_document_versions WHERE owner_id = #{ownerId} AND document_id ="
          + " #{documentId}")
  int deleteDocumentVersions(
      @Param("ownerId") String ownerId, @Param("documentId") String documentId);

  @Delete(
      "DELETE FROM knowledge_document_content_assets WHERE owner_id = #{ownerId} AND document_id ="
          + " #{documentId}")
  int deleteDocumentContentAssets(
      @Param("ownerId") String ownerId, @Param("documentId") String documentId);

  @Delete(
      "DELETE FROM knowledge_document_attachments WHERE owner_id = #{ownerId} AND document_id ="
          + " #{documentId}")
  int deleteDocumentAttachments(
      @Param("ownerId") String ownerId, @Param("documentId") String documentId);

  @Delete(
      "DELETE FROM knowledge_document_blocks WHERE owner_id = #{ownerId} AND document_id ="
          + " #{documentId}")
  int deleteDocumentBlocks(
      @Param("ownerId") String ownerId, @Param("documentId") String documentId);

  @Delete(
      "DELETE FROM knowledge_document_links WHERE owner_id = #{ownerId} AND (source_document_id ="
          + " #{documentId} OR target_document_id = #{documentId})")
  int deleteDocumentLinks(@Param("ownerId") String ownerId, @Param("documentId") String documentId);

  @Delete(
      "DELETE FROM knowledge_document_tags WHERE owner_id = #{ownerId} AND document_id ="
          + " #{documentId}")
  int deleteDocumentTags(@Param("ownerId") String ownerId, @Param("documentId") String documentId);

  @Update(
      """
      UPDATE knowledge_document_navigation
      SET parent_id = NULL, "position" = NULL
      WHERE owner_id = #{ownerId} AND parent_id = #{documentId}
      """)
  int detachChildNavigation(
      @Param("ownerId") String ownerId, @Param("documentId") String documentId);

  @Delete(
      "DELETE FROM knowledge_document_navigation WHERE owner_id = #{ownerId} AND document_id ="
          + " #{documentId}")
  int deleteDocumentNavigation(
      @Param("ownerId") String ownerId, @Param("documentId") String documentId);

  @Delete(
      "DELETE FROM knowledge_operations WHERE owner_id = #{ownerId} AND document_id ="
          + " #{documentId}")
  int deleteDocumentOperations(
      @Param("ownerId") String ownerId, @Param("documentId") String documentId);

  @Delete(
      "DELETE FROM knowledge_documents WHERE owner_id = #{ownerId} AND id = #{documentId} AND"
          + " trashed_at IS NOT NULL")
  int deleteTrashedDocument(
      @Param("ownerId") String ownerId, @Param("documentId") String documentId);
}
