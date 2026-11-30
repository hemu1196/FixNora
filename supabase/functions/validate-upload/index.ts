import { createClient } from 'npm:@supabase/supabase-js@2';

const headers = { 'Content-Type': 'application/json' };
const reply = (status: number, message: string) => new Response(JSON.stringify({error: message}), {status, headers});
Deno.serve(async (req) => {
  if (req.method !== 'POST') return reply(405, 'POST required');
  const authorization = req.headers.get('Authorization');
  if (!authorization?.startsWith('Bearer ')) return reply(401, 'Sign in required');
  const url = Deno.env.get('SUPABASE_URL')!;
  const userClient = createClient(url, Deno.env.get('SUPABASE_ANON_KEY')!, {global: {headers: {Authorization: authorization}}});
  const {data: {user}, error: authError} = await userClient.auth.getUser();
  if (authError || !user) return reply(401, 'Invalid session');
  const {data: profile} = await userClient.from('profiles').select('role,suspended').eq('id',user.id).single();
  if (!profile || profile.suspended) return reply(403, 'Active account required');
  // Read with a hard byte bound, including chunked requests without Content-Length.
  const reader = req.body?.getReader();
  if (!reader) return reply(400,'Image required');
  const chunks: Uint8Array[] = []; let size = 0;
  for (;;) {
    const {done,value} = await reader.read(); if (done) break;
    size += value.length;
    if (size > 5242880) { await reader.cancel(); return reply(413,'Maximum image size is 5 MB'); }
    chunks.push(value);
  }
  const bytes = new Uint8Array(size); let at=0;
  for (const chunk of chunks) {bytes.set(chunk,at); at+=chunk.length;}
  const bucket = req.headers.get('x-bucket') || '';
  const mime = req.headers.get('Content-Type')?.split(';')[0];
  const filename = req.headers.get('x-filename') || '';
  const allowed = ['technician-verification','business-verification','device-issues','profile-photos'];
  if (!allowed.includes(bucket)) return reply(400,'Invalid upload purpose');
  if (bucket.endsWith('verification') && profile.role!=='technician') return reply(403,'Technician required');
  if (bucket==='profile-photos' && size>2097152) return reply(413,'Profile photos must be at most 2 MB');
  const png = size>=24 && [137,80,78,71,13,10,26,10].every((v,i)=>bytes[i]===v);
  const jpg = size>=4 && bytes[0]===255 && bytes[1]===216 && bytes[2]===255 && bytes[size-2]===255 && bytes[size-1]===217;
  if (!(png && mime==='image/png' && /\.png$/i.test(filename)) && !(jpg && mime==='image/jpeg' && /\.jpe?g$/i.test(filename))) return reply(400,'Valid PNG or JPEG with matching extension and content type required');
  const path = `${user.id}/${crypto.randomUUID()}.${png?'png':'jpg'}`;
  const admin = createClient(url,Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const {error} = await admin.storage.from(bucket).upload(path,bytes,{contentType: mime,upsert:false});
  if (error) return reply(400,'Upload failed');
  if (bucket.endsWith('verification')) {
    const {error: recordError} = await userClient.rpc('record_verification', {p_bucket:bucket,p_path:path,p_business:req.headers.get('x-business-id') || null});
    if (recordError) {await admin.storage.from(bucket).remove([path]); return reply(400,'Unable to register verification document');}
  }
  return new Response(JSON.stringify({path,bucket}),{status:201,headers});
});
