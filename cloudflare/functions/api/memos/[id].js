import { guarded } from '../../../lib/http.js';
import { removeMemo, saveMemo } from '../../../lib/memos.js';

export function onRequestPut(context) {
  return guarded(() => saveMemo(context));
}

export function onRequestDelete(context) {
  return guarded(() => removeMemo(context));
}
