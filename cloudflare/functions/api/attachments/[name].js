import { deleteAttachment, getAttachment, putAttachment } from '../../../lib/attachments.js';
import { guarded } from '../../../lib/http.js';

export function onRequestGet(context) {
  return guarded(() => getAttachment(context));
}

export function onRequestPut(context) {
  return guarded(() => putAttachment(context));
}

export function onRequestDelete(context) {
  return guarded(() => deleteAttachment(context));
}
