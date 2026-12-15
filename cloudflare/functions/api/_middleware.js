import { authorize } from '../../lib/auth.js';
import { json } from '../../lib/http.js';

export async function onRequest(context) {
  try {
    const denied = await authorize(context.request, context.env);
    if (denied) return denied;
    return await context.next();
  } catch {
    return json({ error: 'server_error' }, 500);
  }
}
