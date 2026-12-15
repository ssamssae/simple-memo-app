export function json(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'cache-control': 'no-store',
    },
  });
}

export function jpegResponse(bytes) {
  return new Response(bytes, {
    status: 200,
    headers: {
      'content-type': 'image/jpeg',
      'x-content-type-options': 'nosniff',
      'cache-control': 'no-store',
    },
  });
}

export function sameOrigin(request) {
  const header = request.headers.get('Origin');
  if (!header) return false;
  let declared;
  try {
    declared = new URL(header).origin;
  } catch {
    return false;
  }
  return declared === new URL(request.url).origin;
}

export async function guarded(work) {
  try {
    return await work();
  } catch {
    return json({ error: 'server_error' }, 500);
  }
}
