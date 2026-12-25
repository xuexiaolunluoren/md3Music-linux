/// just_audio 用此代码表示一次加载被后续 setUrl 中断，属于快速切歌的正常信号。
const int interruptedPlayerLoadErrorCode = 10000000;

/// 只有当前请求已经装载成功后的错误才转成可见播放失败。
///
/// 装载阶段错误由对应 setUrl Future 返回给调用方处理；过期请求的错误事件
/// 不能覆盖新曲目状态。
bool shouldHandlePlaybackErrorEvent({
  required int errorCode,
  required bool isCurrentRequest,
  required bool loadCompleted,
}) {
  if (errorCode == interruptedPlayerLoadErrorCode) return false;
  return isCurrentRequest && loadCompleted;
}

/// 判断当前解码错误是否发生在曲目结尾附近。
///
/// 部分在线音频流最后一个包不完整时，libmpv 会在距离时长结束不足 1 秒处
/// 报 `Error decoding audio.`（而不是发 completed），导致播放器停在曲尾，
/// 既不自动切歌也永远等不到 completed。落在这个尾窗内的错误按曲目自然
/// 播完处理，避免整条播放队列被一首歌卡死。
bool isEndOfTrackDecodeError({
  required Duration position,
  required Duration duration,
  int trailingToleranceMs = 2000,
}) {
  if (position <= Duration.zero || duration <= Duration.zero) return false;
  final remaining = duration - position;
  return remaining <= Duration(milliseconds: trailingToleranceMs);
}
