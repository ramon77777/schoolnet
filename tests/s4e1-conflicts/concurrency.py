"""Disconnected PG17.6 concurrency test; no hosted access. Real independent psql transactions."""
import json
import os
import queue
import re
import subprocess
import sys
import threading
import time

assert os.environ.get("CI") == "true"
cid = sys.argv[1]
assert re.fullmatch(r"[0-9a-f]{64}", cid)
base = ["docker", "exec", "-i", cid, "psql", "-X", "-qAt", "-v", "ON_ERROR_STOP=1", "-v", "VERBOSITY=verbose", "-U", "postgres", "-d", "postgres"]
assert subprocess.check_output(["docker","inspect","--format","{{.HostConfig.NetworkMode}}",cid],text=True).strip()=="none"
sessions = []
checks = 0

def uid(n):
    return f"00000000-0000-4000-8000-{n:012d}"

def literal(s):
    return "NULL" if s is None else "'" + str(s).replace("'", "''") + "'"

def check(ok, label):
    global checks
    assert ok, label
    checks += 1
    print("PASS:", label, flush=True)

def owner(sql):
    r = subprocess.run(base, input=sql+";\n", text=True, capture_output=True, timeout=25)
    assert r.returncode == 0, r.stderr
    return r.stdout.strip()

def command(actor, sql):
    return f"SELECT public.qa_claim({actor}); SET ROLE authenticated; {sql};\n"

def single(actor, sql, expected=None):
    r = subprocess.run(base, input=command(actor, sql), text=True, capture_output=True, timeout=25)
    if expected:
        code, msg = expected
        assert r.returncode != 0 and f"{code}: {msg}" in r.stderr, r.stderr
        assert "DETAIL:" not in r.stderr, r.stderr
        return
    assert r.returncode == 0, r.stderr
    return r.stdout.strip().splitlines()[-1]

class Session:
    def __init__(self, actor=None):
        self.p = subprocess.Popen(base, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1)
        self.q = queue.Queue()
        self.lines = []
        def pump():
            for line in self.p.stdout:
                self.q.put(line.rstrip())
            self.q.put(None)
        threading.Thread(target=pump, daemon=True).start()
        sessions.append(self)
        self.send("SELECT pg_backend_pid();\n\\echo PID_READY\n")
        self.until("PID_READY")
        self.pid = int(self.lines[-2])
        self.send("BEGIN; SET LOCAL statement_timeout='20s'; SET LOCAL lock_timeout='15s';\n")
        if actor is not None:
            self.send(f"SELECT public.qa_claim({actor}); SET LOCAL ROLE authenticated;\n")
        self.send("\\echo TX_READY\n")
        self.until("TX_READY")
    def send(self, text):
        self.p.stdin.write(text)
        self.p.stdin.flush()
    def until(self, marker, timeout=25):
        deadline=time.monotonic()+timeout
        while time.monotonic()<deadline:
            line=self.q.get(timeout=max(.1,deadline-time.monotonic()))
            if line is None:
                raise AssertionError("Session exited before "+marker+": "+ "\n".join(self.lines))
            self.lines.append(line)
            if line==marker: return
        raise AssertionError("Missing marker "+marker)
    def start(self, sql):
        self.send(sql+";\n\\echo OP_READY\n")
    def ready(self):
        self.until("OP_READY")
        return self.lines[-2] if len(self.lines)>1 else ""
    def commit(self):
        self.send("COMMIT;\n\\echo COMMITTED\n\\q\n")
        self.until("COMMITTED")
        assert self.p.wait(timeout=10)==0
    def error(self, code, msg):
        deadline=time.monotonic()+25
        while True:
            line=self.q.get(timeout=max(.1,deadline-time.monotonic()))
            if line is None: break
            self.lines.append(line)
        assert self.p.wait(timeout=5)!=0
        s="\n".join(self.lines)
        assert f"{code}: {msg}" in s, s
        assert "DETAIL:" not in s, s
    def close(self):
        if self.p.poll() is None:
            self.p.terminate()
            try: self.p.wait(timeout=5)
            except subprocess.TimeoutExpired: self.p.kill()

def blocked(holder, waiter):
    deadline=time.monotonic()+8
    while time.monotonic()<deadline:
        if waiter.p.poll() is not None:
            raise AssertionError("Waiter exited without waiting")
        if owner(f"SELECT {holder.pid}=ANY(pg_blocking_pids({waiter.pid}))")=="t":
            return
        time.sleep(.1)
    raise AssertionError("No real lock wait observed")

def race(label, actor1, sql1, actor2, sql2, error=None):
    a=Session(actor1); a.start(sql1); av=a.ready()
    b=Session(actor2); b.start(sql2); blocked(a,b)
    a.commit()
    if error: b.error(*error)
    else: b.ready(); b.commit()
    check(True,label)
    return av

def create(school, link, day, start, end, room=None):
    return f"SELECT public.schoolnet_school_slot_create('{uid(school)}','{uid(201)}','{uid(link)}',{day},'{start}','{end}',{literal(room)})->>'id'"

def archive(school, room, version=1):
    return f"SELECT public.schoolnet_school_room_set_active('{uid(school)}','{room}',{version},false)->>'id'"

def legacy(day,start,end,room=None,active=True):
    return f"SELECT public.schoolnet_legacy_slot_write('create',NULL,'{uid(201)}','{uid(301)}','{uid(401)}','{uid(4)}',{day},'{start}','{end}',{literal(room)},NULL,{str(active).lower()})"

def room(actor,school,name):
    return single(actor,f"SELECT public.schoolnet_school_room_create('{uid(school)}','{name}',40,NULL)->>'id'")

def count(day,start,end):
    return int(owner(f"SELECT count(*) FROM public.timetable_slots WHERE day_of_week={day} AND starts_at='{start}' AND ends_at='{end}' AND is_active"))

try:
    # Exact constraint inventory and privileges.
    check(owner("SELECT count(*) FROM pg_constraint WHERE conrelid='public.timetable_slots'::regclass AND contype='x' AND convalidated AND NOT condeferrable")=="3","three immediate exclusions intact")
    check(owner("SELECT NOT has_table_privilege('authenticated','public.timetable_slots','INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') AND NOT has_table_privilege('anon','public.timetable_slots','INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') AND NOT has_table_privilege('authenticated','public.rooms','TRUNCATE,REFERENCES,TRIGGER')")=="t","raw writes and truncate closed")
    ra=room(2,101,"Collision room"); r1=room(2,101,"Race room 1"); r2=room(2,101,"Race room 2")
    # Class, room and teacher conflicts are tested independently.
    race("class conflict, two admins, observed lock",2,create(101,901,3,"08:00","09:00"),8,create(101,906,3,"08:00","09:00"),("23P01","E1_SLOT_CLASS_BUSY"))
    check(count(3,"08:00","09:00")==1,"one class winner")
    race("room conflict, distinct classes/teachers",2,create(101,901,3,"10:00","11:00",ra),8,create(101,905,3,"10:00","11:00",ra),("23P01","E1_SLOT_ROOM_BUSY"))
    check(count(3,"10:00","11:00")==1,"one room winner")
    race("teacher conflict within school",2,create(101,901,3,"12:00","13:00"),8,create(101,904,3,"12:00","13:00"),("23P01","E1_SLOT_TEACHER_BUSY"))
    check(count(3,"12:00","13:00")==1,"one teacher winner")
    race("teacher conflict across schools, no error detail",2,create(101,901,4,"08:00","09:00"),3,create(102,903,4,"08:00","09:00"),("23P01","E1_SLOT_TEACHER_BUSY"))
    check(count(4,"08:00","09:00")==1,"one cross-school winner")
    race("V2 then V1, sanitized legacy RPC",2,create(101,901,4,"10:00","11:00"),1,legacy(4,"10:00","11:00"),("23P01","E1_SLOT_TEACHER_BUSY"))
    check(count(4,"10:00","11:00")==1,"one V2/V1 winner")
    race("V1 then V2, sanitized V2 RPC",1,legacy(4,"12:00","13:00"),2,create(101,901,4,"12:00","13:00"),("23P01","E1_SLOT_TEACHER_BUSY"))
    check(count(4,"12:00","13:00")==1,"one V1/V2 winner")
    a=Session(2); a.start(create(101,901,5,"08:00","09:00")); a.ready()
    b=Session(3); b.start(create(102,902,5,"08:00","09:00")); b.ready(); b.commit(); a.commit()
    check(count(5,"08:00","09:00")==2,"independent schools reserve same time concurrently")
    race("booking first blocks room archive",2,create(101,901,5,"10:00","11:00",r1),8,archive(101,r1),("23514","E1_ROOM_IN_USE"))
    check(owner(f"SELECT is_active FROM public.rooms WHERE id='{r1}'")=="t","occupied room stays active")
    race("archive first blocks booking",8,archive(101,r2),2,create(101,901,5,"12:00","13:00",r2),("42501","E1_SLOT_ROOM_UNAVAILABLE"))
    check(count(5,"12:00","13:00")==0,"no booking in archived room")
    # Two writers editing one version: row locking and optimistic version check.
    s=single(2,create(101,901,6,"08:00","09:00"))
    upd=lambda end: f"SELECT public.schoolnet_school_slot_update('{uid(101)}','{uid(201)}','{s}',1,'{uid(901)}',6,'08:00','{end}')->>'id'"
    race("concurrent edit rejects stale version",2,upd("09:30"),8,upd("10:00"),("40001","E1_SLOT_STALE_VERSION"))
    check(owner(f"SELECT row_version=2 AND ends_at='09:30' FROM public.timetable_slots WHERE id='{s}'")=="t","winner edit retained")
    # Revocation wins when committed first. Existing reservations are retained and flagged stale.
    revoke=f"UPDATE public.schoolnet_school_teacher_subject_assignments SET status='revoked',revoked_at=now() WHERE id='{uid(801)}'"
    race("assignment revocation before booking",None,revoke,2,create(101,901,6,"10:00","11:00"),("42501","E1_SLOT_SOURCE_UNAVAILABLE"))
    check(count(6,"10:00","11:00")==0,"no new booking after revocation")
    items=json.loads(single(2,f"SELECT public.schoolnet_school_slot_catalog('{uid(101)}','{uid(201)}')"))["items"]
    check(any(i["id"]==s and i["sourceAvailable"] is False for i in items),"catalog marks stale source without erasing reservation")
    owner(f"UPDATE public.schoolnet_school_teacher_subject_assignments SET status='active',revoked_at=NULL WHERE id='{uid(801)}'")
    race("booking before revocation serializes authority",2,create(101,901,6,"12:00","13:00"),None,revoke)
    check(count(6,"12:00","13:00")==1,"reservation before revocation retained for explicit release")
    owner(f"UPDATE public.schoolnet_school_teacher_subject_assignments SET status='active',revoked_at=NULL WHERE id='{uid(801)}'")
    # Session revocation and actual year rollover (fixture owner, not production RPC).
    race("session deletion before booking",None,f"DELETE FROM auth.sessions WHERE id='{uid(18)}'",8,create(101,901,7,"08:00","09:00"),("42501","E1_ROOM_UNAVAILABLE"))
    check(count(7,"08:00","09:00")==0,"revoked session cannot reserve")
    owner(f"INSERT INTO auth.sessions VALUES('{uid(18)}','{uid(8)}',NULL)")
    owner(f"INSERT INTO public.school_years(id,name,is_current,starts_on,ends_on) VALUES('{uid(202)}','Next fixture year',false,'2027-09-01','2028-07-31')")
    race("rollover before booking",None,f"UPDATE public.school_years SET is_current=false WHERE id='{uid(201)}'; UPDATE public.school_years SET is_current=true WHERE id='{uid(202)}'",2,create(101,901,7,"10:00","11:00"),("42501","E1_SLOT_SOURCE_UNAVAILABLE"))
    check(count(7,"10:00","11:00")==0,"archived year cannot receive booking")
    owner(f"UPDATE public.school_years SET is_current=(id='{uid(201)}')")
    # Explicitly reject stale transaction snapshots for V2 writes.
    rr=subprocess.run(base,input=f"BEGIN ISOLATION LEVEL REPEATABLE READ; SELECT public.qa_claim(2); SET LOCAL ROLE authenticated; {create(101,901,7,'12:00','13:00')};\n",text=True,capture_output=True,timeout=25)
    check(rr.returncode!=0 and "0A000: E1_REQUIRES_READ_COMMITTED" in rr.stderr,"repeatable-read writes refused")
    # Legacy RPC lifecycle; global admin must not gain a V2 row.
    v=single(1,legacy(7,"14:00","15:00",active=False))
    check(owner(f"SELECT school_id IS NULL AND NOT is_active FROM public.timetable_slots WHERE id='{v}'")=="t","legacy create returns ID")
    check(single(1,f"SELECT public.schoolnet_legacy_slot_write('update','{v}','{uid(201)}','{uid(301)}','{uid(401)}','{uid(4)}',7,'14:00','15:30',NULL,NULL,true)")==v,"legacy update returns ID")
    check(single(1,f"SELECT public.schoolnet_legacy_slot_write(p_action=>'set_active',p_slot_id=>'{v}',p_active=>false)")==v,"legacy set active returns ID")
    check(single(1,f"SELECT public.schoolnet_legacy_slot_write('delete','{v}')")==v,"legacy delete returns ID")
    single(2,legacy(7,"15:00","16:00"),("42501","E1_LEGACY_UNAVAILABLE"))
    check(True,"school admin cannot write legacy RPC")
    single(1,f"SELECT public.schoolnet_legacy_slot_write('delete','{s}')",("42501","E1_LEGACY_UNAVAILABLE"))
    check(True,"global admin cannot delete V2")
    single(1,"UPDATE public.timetable_slots SET notes='raw' WHERE id=public.qa_id(601)",("42501","permission denied for table timetable_slots"))
    check(True,"raw authenticated write denied")
    check(owner("SELECT count(*)=0 FROM public.notifications n JOIN public.timetable_slots t ON t.id=n.related_id WHERE t.school_id IS NOT NULL")=="t","no V2 notifications")
    check(owner("SELECT NOT EXISTS(SELECT 1 FROM public.timetable_slots t WHERE t.school_id IS NOT NULL AND t.row_version<>(SELECT count(*) FROM schoolnet_private.s4e1_slot_events e WHERE e.slot_id=t.id))")=="t","journal and winning versions atomic")
    print(f"S4E1_CONCURRENCY_PASS={checks}",flush=True)
finally:
    for s in sessions: s.close()
