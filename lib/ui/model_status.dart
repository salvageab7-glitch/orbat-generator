/// Whether the app currently has a usable model API connection.
///
/// Mode 2 is the Agent-plugin mode: the app deliberately has no API key and
/// must show "未连接模型API" even if a model id is pre-filled. In the GUI/CLI
/// modes, a non-empty model id and API key are both required.
bool isModelApiConnected({
  required int mode,
  required String model,
  required String apiKey,
}) {
  return mode != 2 && model.trim().isNotEmpty && apiKey.trim().isNotEmpty;
}
