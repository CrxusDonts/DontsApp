package com.donts.backend.bootstrap;

import static org.assertj.core.api.Assertions.assertThat;

import com.sun.source.util.JavacTask;
import java.io.File;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.TreeMap;
import java.util.TreeSet;
import javax.tools.JavaCompiler;
import javax.tools.StandardJavaFileManager;
import javax.tools.ToolProvider;
import javax.xml.XMLConstants;
import javax.xml.parsers.DocumentBuilderFactory;
import org.junit.jupiter.api.Test;
import org.w3c.dom.Node;
import org.w3c.dom.NodeList;

class ModuleTopologyTest {
  @Test
  void eachAgentPackageBelongsToOneModule() throws IOException {
    JavaCompiler compiler = ToolProvider.getSystemJavaCompiler();
    assertThat(compiler).as("源码检查需要 JDK 25").isNotNull();
    Map<String, Set<String>> owners = new TreeMap<>();
    try (var files = compiler.getStandardFileManager(null, null, null)) {
      for (String module : List.of("agent-core", "agent", "agent-desktop")) {
        for (String sourceSet : List.of("main", "test")) {
          Path root = Path.of("..", module, "src", sourceSet, "java").toAbsolutePath().normalize();
          for (String name : declaredPackages(root, compiler, files)) {
            owners.computeIfAbsent(name, ignored -> new TreeSet<>()).add(module);
          }
        }
      }
    }
    owners.values().removeIf(modules -> modules.size() == 1);
    assertThat(owners).as("多个 Agent 构件共同声明的包及其所属模块（含测试源码）").isEmpty();
  }

  private static Set<String> declaredPackages(
      Path root, JavaCompiler compiler, StandardJavaFileManager files) throws IOException {
    List<Path> sources;
    try (var paths = Files.walk(root)) {
      sources =
          paths
              .filter(path -> path.toString().endsWith(".java"))
              .filter(path -> !path.getFileName().toString().equals("module-info.java"))
              .toList();
    }
    assertThat(sources).as("%s 的 Java 源码", root).isNotEmpty();
    var units = files.getJavaFileObjectsFromPaths(sources);
    JavacTask task =
        (JavacTask)
            compiler.getTask(
                null, files, null, List.of("-proc:none", "--release", "25"), null, units);
    Set<String> packages = new TreeSet<>();
    for (var unit : task.parse()) {
      Path source = files.asPath(unit.getSourceFile());
      String declared = Objects.toString(unit.getPackageName(), "");
      String expected =
          root.relativize(source.getParent()).toString().replace(File.separatorChar, '.');
      assertThat(declared).as("%s 的包声明应与目录一致", source).isNotEmpty().isEqualTo(expected);
      packages.add(declared);
    }
    return packages;
  }

  @Test
  void reactorKeepsBusinessBoundariesInsteadOfOneModulePerFeatureOrLayer() throws Exception {
    DocumentBuilderFactory xml = DocumentBuilderFactory.newInstance();
    xml.setFeature(XMLConstants.FEATURE_SECURE_PROCESSING, true);
    xml.setAttribute(XMLConstants.ACCESS_EXTERNAL_DTD, "");
    xml.setAttribute(XMLConstants.ACCESS_EXTERNAL_SCHEMA, "");
    NodeList children =
        xml.newDocumentBuilder()
            .parse(Path.of("..", "pom.xml").toFile())
            .getDocumentElement()
            .getElementsByTagName("modules")
            .item(0)
            .getChildNodes();
    List<String> modules = new ArrayList<>();
    for (int index = 0; index < children.getLength(); index++) {
      Node child = children.item(index);
      if (child.getNodeName().equals("module")) {
        modules.add(child.getTextContent().strip());
      }
    }
    assertThat(modules)
        .containsExactly(
            "common",
            "identity",
            "asset",
            "knowledge",
            "capture",
            "blog",
            "agent-core",
            "agent-desktop",
            "agent",
            "backend-app");
  }
}
