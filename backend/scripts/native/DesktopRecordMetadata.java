import com.donts.backend.common.json.JsonUtils;
import java.io.IOException;
import java.lang.reflect.GenericArrayType;
import java.lang.reflect.ParameterizedType;
import java.lang.reflect.RecordComponent;
import java.lang.reflect.Type;
import java.lang.reflect.WildcardType;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;

/**
 * 仅由 Native 构建的 JDK 运行。入口是 Jackson 实际读写的独立协议类型。
 * 从编译产物读取记录组件，递归纳入嵌套 DTO、列表元素和数组，不扫描应用类路径。
 */
final class DesktopRecordMetadata {
  private static final List<String> ROOTS =
      List.of(
          "com.donts.backend.desktop.DesktopMain$Packet",
          "com.donts.backend.desktop.Conversation",
          "com.donts.backend.desktop.DesktopMemoryFile$Snapshot",
          "com.donts.backend.agent.application.model.ModelContextWindowPolicy$CatalogSnapshot",
          "com.donts.backend.agent.application.task.dto.DelegatedAssignment",
          "com.donts.backend.agent.infrastructure.engine.delegation.DelegatedToolResultItem",
          "com.donts.backend.agent.infrastructure.engine.model.ModelRequestObservation$WireRequest");

  private record Method(String name, List<String> parameterTypes) {}

  private record Entry(String type, List<Method> methods) {}

  private final Map<String, Entry> entries = new TreeMap<>();

  public static void main(String[] args) throws IOException, ReflectiveOperationException {
    var generator = new DesktopRecordMetadata();
    for (String root : ROOTS) {
      generator.collect(Class.forName(root, false, DesktopRecordMetadata.class.getClassLoader()));
    }
    generator.write(Path.of(args[0]), Path.of(args[1]));
  }

  private void collect(Type type) throws ReflectiveOperationException {
    switch (type) {
      case ParameterizedType generic -> {
        collect(generic.getRawType());
        for (Type argument : generic.getActualTypeArguments()) {
          collect(argument);
        }
      }
      case GenericArrayType array -> collect(array.getGenericComponentType());
      case WildcardType wildcard -> {
        for (Type bound : wildcard.getUpperBounds()) {
          collect(bound);
        }
      }
      case Class<?> value when value.isArray() -> collect(value.componentType());
      case Class<?> value when value.getName().startsWith("com.donts.backend.") -> register(value);
      default -> {
        // JDK 与第三方类型沿用库的配置。泛型占位符的实际参数由声明位置提供。
      }
    }
  }

  private void register(Class<?> type) throws ReflectiveOperationException {
    String name = type.getName();
    if (entries.containsKey(name)) {
      return;
    }
    if (!type.isRecord()) {
      throw new IllegalArgumentException("新增的本机协议类型需要显式检查映射方式 " + name);
    }
    RecordComponent[] fields = type.getRecordComponents();
    Class<?>[] parameters = Arrays.stream(fields).map(RecordComponent::getType).toArray(Class[]::new);
    type.getDeclaredConstructor(parameters);
    var methods = new ArrayList<Method>();
    methods.add(new Method("<init>", Arrays.stream(parameters).map(Class::getTypeName).toList()));
    entries.put(name, new Entry(name, methods));
    // Jackson 会为嵌套集合构造运行时数组，即使 Java 声明只写了 List<T>。
    entries.put(name + "[]", new Entry(name + "[]", null));
    for (RecordComponent field : fields) {
      methods.add(new Method(field.getAccessor().getName(), List.of()));
      collect(field.getGenericType());
    }
  }

  private void write(Path output, Path manual) throws IOException {
    // 不允许把 Tracing Agent 采集的旧签名再次复制回受版本管理的配置。
    Map<?, ?> config = JsonUtils.fromJson(Files.readString(manual), Map.class);
    for (Object item : (List<?>) config.get("reflection")) {
      Object type = ((Map<?, ?>) item).get("type");
      if (type instanceof String name && entries.containsKey(name)) {
        throw new IllegalArgumentException("请从手写配置移除自动注册的类型 " + name);
      }
    }
    Path directory = output.resolve("META-INF/native-image/com.donts/desktop-records");
    Files.createDirectories(directory);
    Files.writeString(
        directory.resolve("reachability-metadata.json"),
        JsonUtils.toJson(Map.of("reflection", entries.values())) + "\n");
    System.out.println("Generated Native metadata for " + entries.size() / 2 + " desktop records.");
  }
}
