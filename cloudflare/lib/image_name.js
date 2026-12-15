// Dart Memo.isValidImageFileName 과 같은 규칙.
// JS 의 $ 는 끝 줄바꿈 앞에서도 맞으므로 줄바꿈은 따로 거절한다.
const IMAGE_NAME = /^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$/;

export function isValidImageFileName(name) {
  if (typeof name !== 'string') return false;
  if (name.length < 1 || name.length > 128) return false;
  if (name.includes('..')) return false;
  if (name.includes('/') || name.includes('\\')) return false;
  if (name.includes('\n') || name.includes('\r') || name.includes('\0')) return false;
  return IMAGE_NAME.test(name);
}
