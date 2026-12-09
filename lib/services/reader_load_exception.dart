/// 本地阅读链路自己的失败类型。
///
/// 阅读器原本抛 [ApiException]（定义在联网客户端里），文案本身是本地校验
/// 生成的（'本章暂无可显示正文'）。联网链路删掉之后不能再依赖那个类型，
/// 但「这条消息可以原样给用户看」这条通道要留着，所以单独有一个只带中文
/// 文案的异常。
class ReaderLoadException implements Exception {
  const ReaderLoadException(this.message);

  final String message;

  @override
  String toString() => message;
}
