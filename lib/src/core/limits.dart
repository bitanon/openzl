// Copyright (c) 2026, Sudipto Chandra
// All rights reserved. Check LICENSE file for details.

/// Whether [length] bytes of input pass [limit]; a null limit is none.
/// Throws [ArgumentError] for a negative limit.
bool exceedsLimit(int length, int? limit) {
  if (limit == null) {
    return false;
  }
  if (limit < 0) {
    throw ArgumentError('Negative input limit');
  }
  return length > limit;
}

/// Throws [FormatException] if [size] decoded bytes pass [limit].
void checkOutputSize(int size, int limit) {
  if (size > limit) {
    throw const FormatException('OpenZL output exceeds limit');
  }
}

/// The bytes the transforms of one frame may still write.
///
/// Each transform may write up to the remaining output, a block may chain
/// 64 of them, and a frame may hold any number of blocks. The budget bounds
/// their total work instead: each transform that writes a new stream is
/// charged its bytes plus 4 KiB, about the time a Zstandard call takes to
/// start, and a frame may spend eight times its output size plus 64 KiB.
/// Real graphs write each byte a few times, the C library's at most three
/// and this encoder's four, in few large blocks.
final class WorkBudget {
  /// The budget of a frame that decodes to [size] bytes.
  WorkBudget(int size) : _left = size * 8 + _allowance;

  static const _transformCost = 4 << 10, _allowance = 64 << 10;

  int _left;

  /// Charges a transform that wrote [bytes] bytes. Throws
  /// [FormatException] once the budget is spent.
  void charge(int bytes) {
    _left -= bytes + _transformCost;
    if (_left < 0) {
      throw const FormatException('OpenZL transforms exceed work limit');
    }
  }
}
