package com.donts.backend.bootstrap;

import static org.assertj.core.api.Assertions.assertThat;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;
import java.util.stream.Collectors;
import javax.xml.XMLConstants;
import javax.xml.parsers.DocumentBuilderFactory;
import org.junit.jupiter.api.Test;
import org.w3c.dom.Node;
import org.w3c.dom.NodeList;

class ModuleTopologyTest {
  @Test
  void agentRuntimeAndCloudHostOwnSeparateInfrastructurePackages() throws IOException {
    Set<Path> runtime = infrastructurePackages("agent-core");
    Set<Path> cloud = infrastructurePackages("agent");
    assertThat(runtime).isNotEmpty().doesNotContainAnyElementsOf(cloud);
    assertThat(cloud).isNotEmpty();
  }

  private static Set<Path> infrastructurePackages(String module) throws IOException {
    Path root = Path.of("..", module, "src/main/java/com/donts/backend/agent/infrastructure");
    try (var files = Files.walk(root)) {
      return files
          .filter(file -> file.toString().endsWith(".java"))
          .map(file -> root.relativize(file.getParent()))
          .collect(Collectors.toSet());
    }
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
