package com.donts.backend.application.activity;

import org.apache.ibatis.annotations.Mapper;
import org.apache.ibatis.annotations.Select;

/** 查询数据库支持的 IANA 时区名目录（仅读取 PostgreSQL 系统视图）。 */
@Mapper
interface TimeZoneCatalogMapper {
  @Select("SELECT EXISTS (SELECT 1 FROM pg_timezone_names WHERE name=#{zone})")
  boolean supportsZone(String zone);
}
