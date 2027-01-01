// SCHOOLNET LIVE - Supabase Edge Function
// POST { "session_id": "uuid" } - returns a short-lived Daily meeting credential.
// Daily API key and privileged Supabase key never reach the browser.

import { createClient } from 'npm:@supabase/supabase-js@2';

type SessionRow = {
  id: string;
  course_id: string;
  class_id: string;
  teacher_id: string;
  status: 'scheduled' | 'live' | 'completed' | 'cancelled';
  starts_at: string;
  ends_at: string;
};

type DailyRoom = {
  name?: string;
  url?: string;
  privacy?: string;
};

type StoredRoom = {
  daily_room_name: string;
  daily_room_url: string;
  expires_at: string;
};

class ApiError extends Error {
  constructor(public status: number, message: string) {
    super(message);
  }
}

const DAILY_API = 'https://api.daily.co/v1';
const DAILY_DOMAIN = 'schoolnet-live.daily.co';
const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const EARLY_MINUTES = 15;
const LATE_MINUTES = 10;

function envKey(jsonVariable: string, singleVariable: string, legacyVariable: string): string {
  const explicit = Deno.env.get(singleVariable);
  if (explicit) return explicit;
  try {
    const available = JSON.parse(Deno.env.get(jsonVariable) ?? '{}') as Record<string, unknown>;
    if (typeof available.default === 'string') return available.default;
  } catch {
    // A malformed environment value must fail closed.
  }
  return Deno.env.get(legacyVariable) ?? '';
}

const allowedOrigins = new Set(
  (Deno.env.get('SCHOOLNET_ALLOWED_ORIGINS') ?? '')
    .split(',')
    .map((origin) => origin.trim())
    .filter(Boolean),
);

function responseHeaders(origin: string | null): HeadersInit {
  return {
    ...(origin && allowedOrigins.has(origin) ? { 'Access-Control-Allow-Origin': origin } : {}),
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
    'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
    'Access-Control-Max-Age': '600',
    'Cache-Control': 'no-store',
    'Vary': 'Origin',
  };
}

function respond(payload: unknown, status: number, origin: string | null): Response {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { ...responseHeaders(origin), 'Content-Type': 'application/json; charset=utf-8' },
  });
}

async function dailyRequest<T>(
  apiKey: string,
  path: string,
  method: 'GET' | 'POST' | 'DELETE',
  body?: unknown,
): Promise<{ ok: boolean; status: number; data: T | null }> {
  const result = await fetch(`${DAILY_API}${path}`, {
    method,
    headers: {
      Authorization: `Bearer ${apiKey}`,
      'Content-Type': 'application/json',
    },
    ...(method === 'POST' ? { body: JSON.stringify(body) } : {}),
    signal: AbortSignal.timeout(12000),
  });

  let data: T | null = null;
  try { data = await result.json() as T; } catch { /* Daily returned no JSON. */ }
  return { ok: result.ok, status: result.status, data };
}

function validateDailyRoom(room: DailyRoom | null, roomName: string): asserts room is DailyRoom & {
  name: string;
  url: string;
  privacy: 'private';
} {
  if (!room || room.name !== roomName || room.privacy !== 'private' || !room.url) {
    throw new ApiError(502, 'Configuration de la salle video invalide.');
  }
  try {
    const url = new URL(room.url);
    if (url.protocol !== 'https:' || url.hostname !== DAILY_DOMAIN ||
      url.pathname.replace(/^\/+|\/+$/g, '') !== roomName || url.search || url.hash) {
      throw new Error('Unexpected Daily domain or path');
    }
  } catch {
    throw new ApiError(502, 'Adresse de la salle video invalide.');
  }
}

// Official V2: the same Daily provider, separate deterministic room namespace.
// The caller JWT is carried to PostgreSQL; the privileged V1 client is never used for V2 entitlement.
type OfficialAccess = {
  id: string;
  startsAt: string;
  endsAt: string;
  isTeacher: boolean;
  name: string;
  status: 'scheduled' | 'live';
  providerUserId: string;
  generation: number;
  expiresAt: string;
  reservedAt: string;
};
type OfficialDailyRoom = DailyRoom & { config?: Record<string, unknown> };

async function officialAuthorization(
  caller: ReturnType<typeof createClient>, sessionId: string, prior?: OfficialAccess,
): Promise<OfficialAccess> {
  const { data, error } = await caller.rpc('schoolnet_school_live_admit', {
    p_id: sessionId, p_generation: prior?.generation ?? null, p_expires_at: prior?.expiresAt ?? null,
  });
  if (error) {
    if (error.code === '42501') throw new ApiError(403, 'Acces au cours officiel non autorise.');
    if (error.code === '22023') {
      const message = error.message === 'E2_LIVE_WAIT_TEACHER'
        ? 'En attente du demarrage du cours par l\'enseignant.'
        : 'Cette seance officielle ne peut pas etre rejointe actuellement.';
      throw new ApiError(409, message);
    }
    if (error.message === 'E2_LIVE_ROOM_RECONCILING') throw new ApiError(409, 'La salle est en cours de securisation. Reessayez dans un instant.');
    throw new ApiError(503, 'Verification du cours officiel indisponible.');
  }
  const row = data as OfficialAccess | null;
  if (!row || row.id !== sessionId || typeof row.isTeacher !== 'boolean' || typeof row.name !== 'string'
      || !['scheduled', 'live'].includes(row.status)
      || !UUID_PATTERN.test(row.providerUserId) || !Number.isInteger(row.generation) || row.generation<1 || row.generation>1000000
      || !Number.isFinite(Date.parse(row.expiresAt)) || !Number.isFinite(Date.parse(row.reservedAt))
      || !Number.isFinite(Date.parse(row.startsAt)) || !Number.isFinite(Date.parse(row.endsAt))) {
    throw new ApiError(503, 'Autorisation du cours officiel invalide.');
  }
  return row;
}

async function officialLiveAccess(
  caller: ReturnType<typeof createClient>, dailyKey: string, sessionId: string, origin: string | null,
): Promise<Response> {
  const session = await officialAuthorization(caller, sessionId);
  const startsAt = Date.parse(session.startsAt);
  const endsAt = Date.parse(session.endsAt);
  if (Date.now()-Date.parse(session.reservedAt)>30000) throw new ApiError(409,'Reservation video expiree.');
  const nbf = Math.floor((startsAt - EARLY_MINUTES * 60000) / 1000);
  const roomExp = Math.floor(endsAt / 1000);
  const roomName = officialRoomName(sessionId, session.generation);
  // An existing room requires one GET. Only the authorized teacher can create it.
  const retrieved = await dailyRequest<OfficialDailyRoom>(dailyKey, `/rooms/${encodeURIComponent(roomName)}`, 'GET');
  let room = retrieved.ok ? retrieved.data : null;
  if (!room && retrieved.status === 404) {
    if (!session.isTeacher) throw new ApiError(409, 'La salle officielle n\'est pas encore ouverte.');
    if (Date.now()-Date.parse(session.reservedAt)>30000) throw new ApiError(409,'Reservation video expiree.');
    const created = await dailyRequest<OfficialDailyRoom>(dailyKey, '/rooms', 'POST', {
      name: roomName, privacy: 'private',
      properties: { nbf, exp: roomExp, eject_at_room_exp: true, enable_knocking: false,
        enable_prejoin_ui: true, enable_chat: true },
    });
    room = created.ok ? created.data : null;
    if (!room && (created.status === 400 || created.status === 409)) {
      const raced = await dailyRequest<OfficialDailyRoom>(dailyKey, `/rooms/${encodeURIComponent(roomName)}`, 'GET');
      if (raced.ok) room = raced.data;
    }
  }
  validateDailyRoom(room, roomName);
  if (!room.config || room.config.nbf !== nbf || room.config.exp !== roomExp
      || room.config.eject_at_room_exp !== true || room.config.enable_knocking !== false) {
    throw new ApiError(502, 'Configuration horaire de la salle officielle invalide.');
  }
  const now = Math.floor(Date.now() / 1000);
  // A bounded, provider-enforced lease also terminates access if the worker is unavailable.
  const tokenExp = Math.floor(Date.parse(session.expiresAt) / 1000);
  if (tokenExp <= now || tokenExp > roomExp || tokenExp > now + 600 || now < nbf) throw new ApiError(409, 'La salle officielle est fermee.');
  const credential = await dailyRequest<{ token?: string }>(dailyKey, '/meeting-tokens', 'POST', {
    properties: {
      room_name: roomName, user_id: session.providerUserId, user_name: session.name.slice(0, 100),
      is_owner: session.isTeacher, nbf, exp: tokenExp, eject_at_token_exp: true,
      enable_screenshare: session.isTeacher, start_video_off: !session.isTeacher, start_audio_off: !session.isTeacher,
    },
  });
  if (!credential.ok || !credential.data?.token) throw new ApiError(502, 'Impossible de generer l\'acces temporaire Daily.');
  // Re-evaluate after the provider round trip; a cancellation/revocation during it discards the token.
  const confirmed = await officialAuthorization(caller, sessionId, session);
  if (confirmed.generation !== session.generation || confirmed.providerUserId !== session.providerUserId || confirmed.expiresAt !== session.expiresAt
      || confirmed.isTeacher !== session.isTeacher || confirmed.startsAt !== session.startsAt
      || confirmed.endsAt !== session.endsAt || confirmed.status !== 'live'
      || Math.floor(Date.now() / 1000) >= tokenExp) {
    throw new ApiError(409, 'Le cours officiel a change de statut.');
  }
  return respond({ session_id: sessionId, context: 'school', room_generation: session.generation, room_url: room.url,
    meeting_token: credential.data.token, is_teacher: session.isTeacher, expires_at: new Date(tokenExp * 1000).toISOString() }, 200, origin);
}

// Never recycle an official room name. A revoked session rotates the entire old
// room; deleting it invalidates all credentials bound to it.
function officialRoomName(id: string, generation: number): string {
  if (!UUID_PATTERN.test(id) || !Number.isInteger(generation) || generation<1 || generation>1000000) {
    throw new ApiError(503, 'Travail de securisation invalide.');
  }
  return `sn-v2-${id.replace(/-/g, '')}-${generation}`;
}
type RetiredRoom = { sessionId: string; generation: number; claimId: string; userIds: string[] };
type Presence = { total_count?: number; data?: { id?: string; userId?: string }[] };

async function retireOfficialRoom(dailyKey: string, job: RetiredRoom): Promise<boolean> {
  const roomName = officialRoomName(job.sessionId, job.generation);
  if (!UUID_PATTERN.test(job.claimId) || !Array.isArray(job.userIds) || job.userIds.some((id) => !UUID_PATTERN.test(id))) return false;
  const path = `/rooms/${encodeURIComponent(roomName)}`;
  const oldRoom = await dailyRequest<DailyRoom>(dailyKey, path, 'GET');
  if (oldRoom.status === 404) {
    const absentPresence=await dailyRequest<Presence>(dailyKey,path+'/presence?limit=100','GET');
    return absentPresence.status===404 || (absentPresence.ok && absentPresence.data?.total_count===0);
  }
  if (!oldRoom.ok) return false;
  validateDailyRoom(oldRoom.data, roomName);

  const presence = await dailyRequest<Presence>(dailyKey, path + '/presence?limit=100', 'GET');
  if (!presence.ok || !presence.data || !Number.isInteger(presence.data.total_count) || !Array.isArray(presence.data.data)) return false;
  if (presence.data.total_count! > 0) {
    const ids = presence.data.data.map((p) => p.id).filter((id): id is string => typeof id === 'string' && id.length > 0);
    if (!ids.length || ids.length>100) return false;
    // Provider IDs are the authenticated session UUIDs. Ban all known current
    // identities in this obsolete room; the subsequent deletion prevents reuse.
    const userIds = [...new Set(presence.data.data.map((p) => p.userId).filter((id): id is string => typeof id === 'string' && job.userIds.includes(id)))];
    const ejected = await dailyRequest<{ ejectedIds?: string[] }>(dailyKey, path + '/eject', 'POST', { ids, user_ids: userIds, ban: true });
    if (!ejected.ok || !Array.isArray(ejected.data?.ejectedIds)) return false;
    const after = await dailyRequest<Presence>(dailyKey, path + '/presence?limit=100', 'GET');
    // Don't delete/claim success while participants remain or presence is unknown.
    if (!after.ok || after.data?.total_count !== 0) return false;
  }
  const deletion = await dailyRequest<{ deleted?: boolean; name?: string }>(dailyKey, path, 'DELETE');
  if (!(deletion.status === 404 || deletion.ok && deletion.data?.deleted === true && deletion.data.name === roomName)) return false;
  const confirmation = await dailyRequest<DailyRoom>(dailyKey, path, 'GET');
  return confirmation.status === 404;
}
function workerAuthorized(request: Request, origin: string | null): boolean {
  const expected = Deno.env.get('SCHOOLNET_LIVE_WORKER_SECRET') ?? '';
  const supplied = request.headers.get('x-schoolnet-live-worker') ?? '';
  if (origin || expected.length<32 || supplied.length!==expected.length) return false;
  let difference=0;
  for (let i=0;i<expected.length;i++) difference |= expected.charCodeAt(i)^supplied.charCodeAt(i);
  return difference===0;
}
async function reconcileOfficialRooms(admin: ReturnType<typeof createClient>, dailyKey: string): Promise<Response> {
  const { data, error } = await admin.rpc('schoolnet_school_live_reconcile_claim', { p_limit: 3 });
  if (error || !Array.isArray(data)) throw new ApiError(503, 'Controle de securisation indisponible.');
  const results = await Promise.all((data as RetiredRoom[]).map(async (job) => {
    let absent=false;
    try { absent=await retireOfficialRoom(dailyKey,job); } catch { /* Durable retry, no sensitive provider diagnostics. */ }
    const record=await admin.rpc('schoolnet_school_live_reconcile_result', {
      p_session:job.sessionId,p_generation:job.generation,p_claim:job.claimId,p_absent:absent,
    });
    return absent && !record.error && record.data===true;
  }));
  const allOk=results.every(Boolean);
  const heartbeat=await admin.rpc('schoolnet_school_live_reconcile_heartbeat',{p_ok:allOk});
  const healthy=allOk && !heartbeat.error && heartbeat.data===true;
  return respond({ok:healthy,processed:results.length,providerAbsent:results.filter(Boolean).length},healthy?200:503,null);
}

Deno.serve(async (request: Request): Promise<Response> => {
  const origin = request.headers.get('Origin');
  if (origin && !allowedOrigins.has(origin)) {
    return respond({ error: 'Origine non autorisee.' }, 403, null);
  }
  if (request.method === 'OPTIONS') {
    return new Response(null, { status: 204, headers: responseHeaders(origin) });
  }
  if (request.method !== 'POST') {
    return respond({ error: 'Methode non autorisee.' }, 405, origin);
  }

  try {
    const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
    const publicKey = envKey('SUPABASE_PUBLISHABLE_KEYS', 'SUPABASE_PUBLISHABLE_KEY', 'SUPABASE_ANON_KEY');
    const secretKey = envKey('SUPABASE_SECRET_KEYS', 'SUPABASE_SECRET_KEY', 'SUPABASE_SERVICE_ROLE_KEY');
    const dailyKey = Deno.env.get('DAILY_API_KEY') ?? '';
    if (!supabaseUrl || !publicKey || !secretKey || !dailyKey) {
      throw new ApiError(503, 'Le service de visioconference est indisponible.');
    }

    const bearer = request.headers.get('Authorization') ?? '';
    const match = /^Bearer\s+(\S+)$/i.exec(bearer);
    if (!match) throw new ApiError(401, 'Connexion requise.');

    const raw = await request.text();
    if (raw.length > 2048) throw new ApiError(413, 'Requete trop volumineuse.');
    let body: unknown;
    try { body = JSON.parse(raw); } catch { throw new ApiError(400, 'Corps JSON invalide.'); }
    if (!body || typeof body !== 'object' || Array.isArray(body)) {
      throw new ApiError(400, 'Parametres invalides.');
    }
    const action=(body as Record<string,unknown>).action;
    if (action !== undefined) {
      if (action !== 'reconcile' || (body as Record<string,unknown>).context !== 'school') {
        throw new ApiError(400,'Action invalide.');
      }
      if (!workerAuthorized(request,origin)) throw new ApiError(403,'Action non autorisee.');
      const server=createClient(supabaseUrl,secretKey,{auth:{persistSession:false,autoRefreshToken:false}});
      return await reconcileOfficialRooms(server,dailyKey);
    }
    const sessionId = (body as Record<string, unknown>).session_id;
    if (typeof sessionId !== 'string' || !UUID_PATTERN.test(sessionId)) {
      throw new ApiError(400, 'Identifiant de seance invalide.');
    }

    const context = (body as Record<string, unknown>).context;
    if (context !== undefined && context !== 'school') {
      throw new ApiError(400, 'Contexte de seance invalide.');
    }

    // Independent clients: user auth never modifies the privileged client's headers.
    const clientOptions = { auth: { persistSession: false, autoRefreshToken: false } };
    const authClient = createClient(supabaseUrl, publicKey, clientOptions);
    const admin = createClient(supabaseUrl, secretKey, clientOptions);
    const { data: authData, error: authError } = await authClient.auth.getUser(match[1]);
    if (authError || !authData.user) throw new ApiError(401, 'Session de connexion invalide.');
    const userId = authData.user.id;

    if (context === 'school') {
      const caller = createClient(supabaseUrl, publicKey, {
        ...clientOptions, global: { headers: { Authorization: `Bearer ${match[1]}` } },
      });
      return await officialLiveAccess(caller, dailyKey, sessionId, origin);
    }

    const [profileResult, sessionResult] = await Promise.all([
      admin.from('profiles').select('id, role, full_name').eq('id', userId).maybeSingle(),
      admin.from('live_sessions')
        .select('id, course_id, class_id, teacher_id, status, starts_at, ends_at')
        .eq('id', sessionId)
        .maybeSingle(),
    ]);
    if (profileResult.error || sessionResult.error) throw new ApiError(503, 'Lecture de la seance indisponible.');
    const profile = profileResult.data;
    const session = sessionResult.data as SessionRow | null;
    if (!profile || !session) throw new ApiError(404, 'Seance introuvable.');
    // Free classes reuse the course authorization, including revoked assignments.
    const { data: group, error: groupError } = await admin.from('classes')
      .select('learning_context').eq('id', session.class_id).maybeSingle();
    if (groupError || !group) throw new ApiError(503, 'Verification de la classe indisponible.');
    if (group.learning_context === 'free_group') {
      const caller = createClient(supabaseUrl, publicKey, {
        ...clientOptions, global: { headers: { Authorization: `Bearer ${match[1]}` } },
      });
      const { data: allowed, error: accessError } = await caller.rpc('can_access_course', { course_uuid: session.course_id });
      if (accessError) throw new ApiError(503, 'Verification du cours indisponible.');
      if (allowed !== true) throw new ApiError(403, 'Votre affectation ou inscription ne donne plus acces a ce cours.');
    }
    if (session.status !== 'scheduled' && session.status !== 'live') {
      throw new ApiError(409, 'Cette seance ne peut plus etre rejointe.');
    }

    const startsAt = Date.parse(session.starts_at);
    const endsAt = Date.parse(session.ends_at);
    const now = Date.now();
    if (!Number.isFinite(startsAt) || !Number.isFinite(endsAt) ||
      now < startsAt - EARLY_MINUTES * 60000 || now >= endsAt) {
      throw new ApiError(409, 'La salle n\'est pas ouverte a cette heure.');
    }

    const isTeacher = profile.role === 'teacher' && session.teacher_id === userId;
    const isStudent = profile.role === 'student';
    if (!isTeacher && !isStudent) throw new ApiError(403, 'Acces reserve aux enseignants et apprenants autorises.');

    if (isTeacher) {
      const [classAssignment, courseAssignment, course] = await Promise.all([
        admin.from('class_teachers').select('class_id').eq('class_id', session.class_id).eq('teacher_id', userId).maybeSingle(),
        admin.from('course_teachers').select('course_id').eq('course_id', session.course_id).eq('teacher_id', userId).maybeSingle(),
        admin.from('courses').select('id, class_id, created_by, status').eq('id', session.course_id).maybeSingle(),
      ]);
      if (classAssignment.error || courseAssignment.error || course.error) {
        throw new ApiError(503, 'Verification des affectations indisponible.');
      }
      if (!classAssignment.data || !course.data || course.data.status !== 'active' ||
        course.data.class_id !== session.class_id ||
        (course.data.created_by !== userId && !courseAssignment.data)) {
        throw new ApiError(403, 'Vous n\'etes plus affecte a ce cours et a cette classe.');
      }
    } else {
      if (session.status !== 'live') {
        throw new ApiError(409, 'En attente du demarrage du cours par l\'enseignant.');
      }
      const [classMember, activeEnrollment] = await Promise.all([
        admin.from('class_students').select('student_id').eq('student_id', userId).eq('class_id', session.class_id).maybeSingle(),
        admin.from('student_enrollments').select('id').eq('student_id', userId)
          .eq('class_id', session.class_id).eq('status', 'active').maybeSingle(),
      ]);
      if (classMember.error || activeEnrollment.error) {
        throw new ApiError(503, 'Verification de l\'inscription indisponible.');
      }
      if (!classMember.data || !activeEnrollment.data) {
        throw new ApiError(403, 'Vous n\'etes pas inscrit dans cette classe.');
      }
    }

    const roomName = `sn-${session.id.replace(/-/g, '')}`;
    const expiryTime = endsAt + LATE_MINUTES * 60000;
    const { data: stored, error: roomReadError } = await admin.from('live_session_rooms')
      .select('daily_room_name, daily_room_url, expires_at')
      .eq('session_id', session.id).maybeSingle();
    if (roomReadError) throw new ApiError(503, 'Acces aux salles indisponible.');

    let roomUrl: string;
    if (stored) {
      const existing = stored as StoredRoom;
      validateDailyRoom({
        name: existing.daily_room_name, url: existing.daily_room_url, privacy: 'private',
      }, roomName);
      if (Date.parse(existing.expires_at) < expiryTime - 1000) {
        throw new ApiError(409, 'Expiration de la salle incoherente.');
      }
      roomUrl = existing.daily_room_url;
    } else {
      // Deterministic name: concurrent calls for one session target the same room.
      const created = await dailyRequest<DailyRoom>(dailyKey, '/rooms', 'POST', {
        name: roomName,
        privacy: 'private',
        properties: {
          nbf: Math.floor((startsAt - EARLY_MINUTES * 60000) / 1000),
          exp: Math.floor(expiryTime / 1000),
          eject_at_room_exp: true,
          enable_prejoin_ui: true,
          enable_chat: true,
        },
      });
      let dailyRoom = created.ok ? created.data : null;
      if (!dailyRoom && (created.status === 400 || created.status === 409)) {
        // Daily may return a conflict if another authorized request won the race.
        const retrieved = await dailyRequest<DailyRoom>(
          dailyKey, `/rooms/${encodeURIComponent(roomName)}`, 'GET',
        );
        if (retrieved.ok) dailyRoom = retrieved.data;
      }
      if (!dailyRoom) throw new ApiError(502, 'Impossible de creer la salle Daily.');
      validateDailyRoom(dailyRoom, roomName);
      roomUrl = dailyRoom.url;

      const { error: saveError } = await admin.from('live_session_rooms').upsert({
        session_id: session.id,
        daily_room_name: roomName,
        daily_room_url: roomUrl,
        expires_at: new Date(expiryTime).toISOString(),
      }, { onConflict: 'session_id' });
      if (saveError) throw new ApiError(503, 'Impossible de memoriser la salle video.');
    }

    // Room-specific, identity-bound token; learners do not receive moderator rights.
    const tokenResponse = await dailyRequest<{ token?: string }>(dailyKey, '/meeting-tokens', 'POST', {
      properties: {
        room_name: roomName,
        user_id: userId,
        user_name: String(profile.full_name ?? (isTeacher ? 'Enseignant' : 'Apprenant')).slice(0, 100),
        is_owner: isTeacher,
        nbf: Math.floor((startsAt - EARLY_MINUTES * 60000) / 1000),
        exp: Math.floor(expiryTime / 1000),
        eject_at_token_exp: true,
        enable_screenshare: isTeacher,
        start_video_off: !isTeacher,
        start_audio_off: !isTeacher,
      },
    });
    if (!tokenResponse.ok || !tokenResponse.data?.token) {
      throw new ApiError(502, 'Impossible de generer l\'acces temporaire Daily.');
    }

    if (isTeacher && session.status === 'scheduled') {
      const { data: started, error: startError } = await admin.from('live_sessions')
        .update({ status: 'live', started_at: new Date().toISOString() })
        .eq('id', session.id).eq('status', 'scheduled').select('id').maybeSingle();
      if (startError) throw new ApiError(503, 'Impossible de demarrer cette seance.');
      if (!started) {
        const { data: latest, error: latestError } = await admin.from('live_sessions')
          .select('status').eq('id', session.id).maybeSingle();
        if (latestError || latest?.status !== 'live') {
          throw new ApiError(409, 'La seance a change de statut.');
        }
      }
    }

    return respond({
      session_id: session.id,
      room_url: roomUrl,
      meeting_token: tokenResponse.data.token,
      is_teacher: isTeacher,
      expires_at: new Date(expiryTime).toISOString(),
    }, 200, origin);
  } catch (error) {
    if (error instanceof ApiError) return respond({ error: error.message }, error.status, origin);
    console.error('SchoolNet Live: unexpected server failure',
      error instanceof Error ? error.message : 'unknown');
    return respond({ error: 'Erreur temporaire du service video.' }, 500, origin);
  }
});
