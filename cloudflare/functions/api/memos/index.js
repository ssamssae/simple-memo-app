import { guarded } from '../../../lib/http.js';
import { listMemos } from '../../../lib/memos.js';

export function onRequestGet(context) {
  return guarded(() => listMemos(context));
}
