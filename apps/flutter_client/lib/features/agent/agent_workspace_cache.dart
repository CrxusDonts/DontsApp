import '../../data/asset_memory_cache.dart';

export '../../data/asset_memory_cache.dart'
    show AssetMemoryCache, readCachedAssetBytes;

/// Transitional alias kept for agent callers and tests; new code should use
/// [AssetMemoryCache] from `data/asset_memory_cache.dart`.
typedef AgentAssetMemoryCache = AssetMemoryCache;
