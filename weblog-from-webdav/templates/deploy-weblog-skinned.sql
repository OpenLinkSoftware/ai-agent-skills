-- Deploy a parameterized, multi-skin weblog index.vsp (with a built-in
-- ?nl_action= newsletter subscribe/confirm/unsubscribe dispatcher) for an
-- arbitrary WebDAV collection.
-- Run as: isql 1111 dba <password> deploy-weblog-skinned.sql
--
-- Unlike deploy-weblog-opl-site.sql / deploy-weblog-opl-site-facet.sql (which
-- are fixed, single-site OpenLink-themed deploys), this template takes the
-- DAV collection, public route, title, tagline and default skin as runtime
-- parameters to DB.DBA.WEBLOG_DAV_DEPLOY_SKINNED, so it can be pointed at any
-- collection without hand-editing the SQL.
--
-- Look-and-feel ("skin") and the newsletter feature are both configuration
-- modalities resolved AT REQUEST TIME by the deployed index.vsp, not baked in
-- at deploy time, so changing either needs no redeploy:
--   weblog:skin               'classic' (default) | 'editorial'
--                              per-request override: ?skin=<name>
--   weblog:newsletterEnabled  'true' | 'false' (default false)
-- Both are read via DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (defined below,
-- persistent -- also used by templates/register-weblog-newsletter.sql),
-- which reads a custom WebDAV property set on the COLLECTION resource itself
-- with DB.DBA.DAV_PROP_SET, the same property mechanism already used for the
-- per-post schema:category / schema:position facet metadata.
--
-- See references/skin-authoring-contract.md for what a skin must supply.

CREATE PROCEDURE DB.DBA.TMP_DEPLOY_WEBLOG_SKINNED_VHOST_REMOVE (IN _lh varchar, IN _vh varchar, IN _lp varchar)
{
  declare exit handler for sqlstate '*' { ; };
  DB.DBA.VHOST_REMOVE (lhost=>_lh, vhost=>_vh, lpath=>_lp);
}
;

CREATE PROCEDURE DB.DBA.TMP_DEPLOY_WEBLOG_SKINNED_DEFAULT_PIN (IN _coll varchar, IN _dav_user varchar)
{
  declare _pwd, _target varchar;
  declare _existing, _rc int;
  declare exit handler for sqlstate '*' { ; };

  if (_coll is null or _coll = '') return 0;
  if (subseq (_coll, length (_coll) - 1) <> '/') _coll := _coll || '/';
  _existing := 0;
  _target := null;

  select count(*) into _existing
    from WS.WS.SYS_DAV_RES R, WS.WS.SYS_DAV_PROP P
   where (R.RES_FULL_PATH like _coll || '%.html'
       or R.RES_FULL_PATH like _coll || '%.md')
     and R.RES_NAME not like '._%'
     and R.RES_NAME not in ('index.vsp', 'newsletter.vsp')
     and P.PROP_PARENT_ID = R.RES_ID
     and P.PROP_TYPE = 'R'
     and P.PROP_NAME = 'schema:position'
     and trim (cast (P.PROP_VALUE as varchar)) <> ''
     and trim (cast (P.PROP_VALUE as varchar)) <> '0';

  if (_existing > 0) return 0;

  for (select top 1 RES_FULL_PATH as _path
         from WS.WS.SYS_DAV_RES
        where (RES_FULL_PATH like _coll || '%.html'
            or RES_FULL_PATH like _coll || '%.md')
          and RES_NAME not like '._%'
          and RES_NAME not in ('index.vsp', 'newsletter.vsp')
        order by RES_MOD_TIME desc, RES_NAME desc) do
  {
    _target := _path;
  }

  if (_target is null) return 0;

  -- DAV_PROP_SET_INT, not DAV_PROP_SET as _dav_user -- see the comment on
  -- the admin_action property writes below for why.
  _rc := DB.DBA.DAV_PROP_SET_INT (_target, 'schema:position', '1', null, null, 0, 0, 1);
  return _rc;
}
;

-- VAL (Virtuoso Authentication Layer) sign-in for the admin dashboard and
-- the action route. VAL is the instance's own login layer: one call,
-- VAL.DBA.get_authentication_details_for_connection, reports who is signed
-- in whatever protocol they used -- a VAL session cookie (password, OpenID
-- Connect, OAuth, ...), a WebID-TLS / client certificate, or HTTP auth --
-- so the weblog never handles passwords itself. Optional: every procedure
-- below falls back to the Digest gate when VAL is not installed.
-- Pattern: https://vos.openlinksw.com/owiki/wiki/VOS/VAL_AuthenticateVspTutorial
CREATE PROCEDURE DB.DBA.WEBLOG_VAL_PRESENT ()
{
  if ((select count (*) from DB.DBA.SYS_PROCEDURES
        where P_NAME = 'VAL.DBA.get_authentication_details_for_connection') > 0)
    return 1;
  return 0;
}
;

-- The ACL resource that stands for "administer this weblog". A VAL ACL
-- rule granting oplacl:Write on it (scope urn:virtuoso:val:scopes:weblog)
-- lets any identity VAL can authenticate -- a WebID, an OpenID Connect or
-- OAuth account, a group -- administer the weblog without a SQL account.
CREATE PROCEDURE DB.DBA.WEBLOG_ADMIN_RESOURCE (IN coll VARCHAR)
{
  return concat ('urn:virtuoso:access:weblog:', coll);
}
;

-- SQL accounts that administer coll: dba, the recorded weblog:adminDavUser,
-- and members of the WEBLOG_OPERATOR role.
CREATE PROCEDURE DB.DBA.WEBLOG_ADMIN_IS_OPERATOR (IN coll VARCHAR, IN uname VARCHAR)
{
  if (not isstring (uname) or trim (uname) = '') return 0;
  uname := trim (uname);
  if (lower (uname) = 'dba') return 1;
  if (lower (uname) = lower (trim (DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:adminDavUser', 'dba'))))
    return 1;
  if (exists (select 1 from DB.DBA.SYS_ROLE_GRANTS G, DB.DBA.SYS_USERS U, DB.DBA.SYS_USERS R
               where U.U_NAME = uname and R.U_NAME = 'WEBLOG_OPERATOR' and R.U_IS_ROLE = 1
                 and G.GI_SUPER = U.U_ID and G.GI_SUB = R.U_ID))
    return 1;
  return 0;
}
;

-- Who VAL says is signed in, and whether they may administer coll.
-- Returns vector (status, serviceId, uname, method):
--   status 1 = allowed, 0 = nobody signed in (or VAL absent),
--   -1 = signed in but not allowed;
--   method = VAL's code (1 session, 2 WebID/client cert, 3 HTTP, 4 OAuth).
-- Allowed: a real SQL account that WEBLOG_ADMIN_IS_OPERATOR accepts or VAL
-- counts as an instance administrator, or any identity granted oplacl:Write
-- on WEBLOG_ADMIN_RESOURCE by a VAL ACL rule. The scope's enabled/disabled
-- state is not honored (honorScopeState 0): a disabled scope would fall
-- back to default access, and admin access must never be a default.
CREATE PROCEDURE DB.DBA.WEBLOG_VAL_ADMIN_CHECK (IN coll VARCHAR)
{
  declare sid, service_id, uname, realm varchar;
  declare is_real, rc int;
  declare cert any;
  if (DB.DBA.WEBLOG_VAL_PRESENT () = 0) return vector (0, null, null, 0);
  realm := null;
  cert := null;
  is_real := 0;
  rc := 0;
  {
    declare exit handler for sqlstate '*' { return vector (0, null, null, 0); };
    rc := VAL.DBA.get_authentication_details_for_connection (
            sid=>sid, serviceId=>service_id, uname=>uname, isRealUser=>is_real,
            realm=>realm, cert=>cert);
  }
  if (service_id is null and uname is null) return vector (0, null, null, rc);
  if (is_real = 1 and isstring (uname))
  {
    if (DB.DBA.WEBLOG_ADMIN_IS_OPERATOR (coll, uname) = 1) return vector (1, service_id, uname, rc);
    if (VAL.DBA.is_admin_user (uname) = 1) return vector (1, service_id, uname, rc);
  }
  if (service_id is not null)
  {
    declare exit handler for sqlstate '*' { return vector (-1, service_id, uname, rc); };
    if (VAL.DBA.check_access_mode_for_resource (
          serviceId=>service_id,
          resource=>DB.DBA.WEBLOG_ADMIN_RESOURCE (coll),
          realm=>realm,
          mode=>VAL.DBA.oplacl_iri ('Write'),
          scope=>'urn:virtuoso:val:scopes:weblog',
          certificate=>cert,
          honorScopeState=>0) = 1)
      return vector (1, service_id, uname, rc);
  }
  return vector (-1, service_id, uname, rc);
}
;

-- Form token for VAL-authenticated admin actions. A session cookie and a
-- client certificate are both sent by the browser automatically, so a
-- form on another site could otherwise submit an admin action as the
-- signed-in admin. The dashboard page puts this token in every form's
-- admin_token field; the action route rejects a VAL-authenticated action
-- without it. The secret is server-side only (registry), never in DAV.
CREATE PROCEDURE DB.DBA.WEBLOG_ADMIN_CSRF (IN coll VARCHAR, IN who VARCHAR)
{
  declare secret any;
  secret := registry_get ('weblog_admin_csrf_secret');
  if (not isstring (secret) or length (secret) < 32)
  {
    secret := md5 (concat (uuid (), cast (now () as varchar), cast (rnd (2147483647) as varchar)));
    registry_set ('weblog_admin_csrf_secret', secret);
  }
  return md5 (concat (secret, '|', coll, '|', coalesce (who, '')));
}
;

-- ==========================================================================
-- Caches for the public weblog page (index.vsp).
--
-- Without them every page view read the content of every post (about
-- 100 MB for the URIBurner weblog's 330 posts) to find their titles, and
-- rebuilt the whole page from scratch; the page also sent no ETag, so a
-- browser could never be told "not modified" (measured 2026-11-19).
--
--   WEBLOG_POST_TITLE_CACHE -- one row per post: the title the post list
--     shows, valid while the post's RES_MOD_TIME is unchanged.
--   WEBLOG_PAGE_CACHE -- one built page per host + query string, valid
--     while WEBLOG_PAGE_FINGERPRINT is unchanged. The fingerprint covers
--     everything the page shows: index.vsp itself, the collection's
--     weblog:* settings, and each post's name, date, category and pin.
--
-- Both are emptied on every install (new code can render differently).
-- ==========================================================================
CREATE PROCEDURE DB.DBA.TMP_WEBLOG_CACHE_TABLES ()
{
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; };
    exec ('CREATE TABLE DB.DBA.WEBLOG_POST_TITLE_CACHE (WPT_RES_ID INTEGER NOT NULL, WPT_MOD DATETIME, WPT_TITLE VARCHAR, PRIMARY KEY (WPT_RES_ID))'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; };
    exec ('CREATE TABLE DB.DBA.WEBLOG_PAGE_CACHE (WPC_COLL VARCHAR NOT NULL, WPC_KEY VARCHAR NOT NULL, WPC_FP VARCHAR, WPC_BODY LONG VARCHAR, WPC_AT DATETIME, PRIMARY KEY (WPC_COLL, WPC_KEY))'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; };
    exec ('CREATE TABLE DB.DBA.WEBLOG_PAGE_CACHE_BASE (WPB_COLL VARCHAR NOT NULL, WPB_BASE VARCHAR NOT NULL, PRIMARY KEY (WPB_COLL, WPB_BASE))'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; };
    exec ('DELETE FROM DB.DBA.WEBLOG_POST_TITLE_CACHE'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; };
    exec ('DELETE FROM DB.DBA.WEBLOG_PAGE_CACHE'); }
}
;
DB.DBA.TMP_WEBLOG_CACHE_TABLES ();
DROP PROCEDURE DB.DBA.TMP_WEBLOG_CACHE_TABLES;

-- The title the post list shows for one post: from the cache while the
-- post is unchanged, else worked out from its content (the same rules the
-- page used inline before) and stored.
CREATE PROCEDURE DB.DBA.WEBLOG_POST_LIST_TITLE (IN rid INTEGER, IN rmod DATETIME, IN rname VARCHAR)
{
  declare t, s, ext, stem varchar;
  declare dpos, title_pos any;
  -- The cache table is reached through exec(), not static SQL: a static
  -- reference stops this procedure compiling wherever the table is not yet
  -- visible, and the page calling it then fails (URIBurner, 2026-11-19:
  -- HTTP 500 after upgrade.sql ran in a client that did not commit each
  -- statement). A cache miss or error just means working the title out.
  t := null;
  {
    declare st, msg varchar;
    declare rows any;
    declare exit handler for sqlstate '*' { t := null; };
    st := '00000';
    rows := null;
    exec ('select WPT_TITLE from DB.DBA.WEBLOG_POST_TITLE_CACHE where WPT_RES_ID = ? and WPT_MOD = ?',
          st, msg, vector (rid, rmod), 1, null, rows);
    if (st = '00000' and rows is not null and length (rows) > 0)
      t := rows[0][0];
  }
  if (t is not null)
    return t;

  dpos := strrchr (rname, '.');
  stem := case when dpos is null then rname else subseq (rname, 0, dpos) end;
  ext := case when dpos is null then '' else lower (subseq (rname, dpos + 1)) end;
  s := '';
  -- Cut the blob BEFORE converting it: blob_to_string() refuses anything
  -- past ~10 MB (SR072). Only the head is needed: the title and an
  -- 8000-byte window, starting at <title> when it sits further in.
  for (select RES_CONTENT as _c from WS.WS.SYS_DAV_RES where RES_ID = rid) do
    s := blob_to_string (subseq (_c, 0, case when length (_c) > 2000000 then 2000000 else length (_c) end));
  title_pos := null;
  if (ext = 'html')
    title_pos := strcasestr (s, '<title');
  if (title_pos is not null and title_pos > 7000)
    s := subseq (s, title_pos, title_pos + 8000);
  else
    s := subseq (s, 0, 8000);

  if (ext = 'html')
  {
    t := regexp_substr ('(?is)<title[^>]*>([^<]*)</title>', s, 1);
    if (t is not null)
    {
      t := trim (t);
      t := DB.DBA.WEBLOG_HTML_UNESCAPE (t);
      t := DB.DBA.WEBLOG_FIX_MOJIBAKE (t);
    }
  }
  else
  {
    -- Markdown: front-matter title:, else the first # heading, else the
    -- stem. (No dollar signs in these patterns: isql treats one as a
    -- macro even inside a loaded file.)
    if (s like '---%')
      t := regexp_substr ('(?m)^title:[[:space:]]*([^[:cntrl:]]+)', s, 1);
    if (t is null or trim (t) = '')
      t := regexp_substr ('(?m)^#[[:space:]]+([^[:cntrl:]]+)', s, 1);
    if (t is not null)
    {
      t := trim (t);
      if (length (t) > 1 and t like '"%"')
        t := subseq (t, 1, length (t) - 1);
      t := DB.DBA.WEBLOG_FIX_MOJIBAKE (t);
    }
    if (t is null or t = '')
      t := stem;
  }
  if (t is null or t = '')
    t := rname;
  {
    declare st, msg varchar;
    declare exit handler for sqlstate '*' { ; };
    st := '00000';
    exec ('insert replacing DB.DBA.WEBLOG_POST_TITLE_CACHE (WPT_RES_ID, WPT_MOD, WPT_TITLE) values (?, ?, ?)',
          st, msg, vector (rid, rmod, t));
  }
  return t;
}
;

-- A digest of everything the public page shows; any change to a post, a
-- category, a pin, a weblog setting or the page template changes it.
-- ==========================================================================
-- Publish date of a post. A post's file time changes whenever the file is
-- re-uploaded, so ordering by it moved old posts to the top after a maintenance
-- edit (URIBurner, 2026-12-07). The date is now recorded once, by path, and
-- kept across re-uploads. Order of precedence:
--   1. the post's DAV property weblog:datePublished (set it to correct a date)
--   2. the date recorded in DB.DBA.WEBLOG_POST_DATE
--   3. first sight: <meta property="article:published_time">, else file time
-- schema:datePublished is deliberately NOT read: in generated pages it often
-- describes the source article, not the post. Do not empty this table.
-- ==========================================================================
CREATE PROCEDURE DB.DBA.TMP_WEBLOG_DATE_TABLE ()
{
  DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; };
  exec ('CREATE TABLE DB.DBA.WEBLOG_POST_DATE (WPD_PATH VARCHAR NOT NULL, WPD_PUBLISHED DATETIME, PRIMARY KEY (WPD_PATH))');
}
;
DB.DBA.TMP_WEBLOG_DATE_TABLE ();
DROP PROCEDURE DB.DBA.TMP_WEBLOG_DATE_TABLE;

CREATE PROCEDURE DB.DBA.WEBLOG_DATE_PARSE (IN s VARCHAR)
{
  declare exit handler for sqlstate '*' { return null; };
  if (s is null) return null;
  s := replace (trim (s), 'T', ' ');
  if (length (s) < 10) return null;
  if (length (s) > 19) s := subseq (s, 0, 19);
  if (length (s) = 16) s := concat (s, ':00');
  if (length (s) <> 19) s := subseq (s, 0, 10);
  return stringdate (s);
}
;

CREATE PROCEDURE DB.DBA.WEBLOG_POST_DATE (IN full_path VARCHAR, IN rid INTEGER, IN rmod DATETIME)
{
  declare d, rows any;
  declare st, msg, head, v varchar;
  declare exit handler for sqlstate '*' { return rmod; };
  for (select PROP_VALUE as _v from WS.WS.SYS_DAV_PROP
        where PROP_PARENT_ID = rid and PROP_TYPE = 'R' and PROP_NAME = 'weblog:datePublished') do
  {
    d := DB.DBA.WEBLOG_DATE_PARSE (cast (_v as varchar));
    if (d is not null) return d;
  }
  -- exec (), as for the caches: no compile-time dependency on the table.
  st := '00000';
  rows := null;
  exec ('select WPD_PUBLISHED from DB.DBA.WEBLOG_POST_DATE where WPD_PATH = ?', st, msg, vector (full_path), 1, null, rows);
  if (st = '00000' and rows is not null and length (rows) > 0)
    return rows[0][0];
  head := '';
  for (select RES_CONTENT as _c from WS.WS.SYS_DAV_RES where RES_ID = rid) do
    head := blob_to_string (subseq (_c, 0, case when length (_c) > 200000 then 200000 else length (_c) end));
  d := null;
  v := regexp_substr ('(?i)property=["'']article:published_time["''][[:space:]]+content=["'']([0-9T: -]+)', head, 1);
  if (v is not null)
    d := DB.DBA.WEBLOG_DATE_PARSE (v);
  if (d is null or d > now ())
    d := rmod;
  st := '00000';
  exec ('insert soft DB.DBA.WEBLOG_POST_DATE (WPD_PATH, WPD_PUBLISHED) values (?, ?)', st, msg, vector (full_path, d));
  return d;
}
;

CREATE PROCEDURE DB.DBA.WEBLOG_PAGE_FINGERPRINT (IN coll VARCHAR)
{
  declare ses, col_id any;
  ses := string_output ();
  for (select RES_MOD_TIME as _m from WS.WS.SYS_DAV_RES where RES_FULL_PATH = coll || 'index.vsp') do
    http (cast (_m as varchar), ses);
  col_id := DB.DBA.DAV_SEARCH_ID (coll, 'C');
  if (isinteger (col_id) and col_id > 0)
  {
    -- Every collection property except rotating tokens.
    for (select PROP_NAME as _n, PROP_VALUE as _v from WS.WS.SYS_DAV_PROP
          where PROP_PARENT_ID = col_id and PROP_TYPE = 'C' and PROP_NAME not like '%Token%'
          order by PROP_NAME) do
      http (concat ('|', _n, '=', cast (_v as varchar)), ses);
  }
  -- Posts are found by folder (RES_COL, indexed), not by path prefix: a
  -- RES_FULL_PATH LIKE prefix scan read the whole WebDAV table on every
  -- request -- about 0.5 s per page view on www.openlinksw.com, 304s
  -- included (2026-11-19), against 1 ms by folder. RES_COL also matches
  -- exactly the files directly in the folder.
  if (isinteger (col_id) and col_id > 0)
  {
    for (select RES_ID as _id, RES_NAME as _n, RES_MOD_TIME as _m from WS.WS.SYS_DAV_RES
          where RES_COL = col_id and (RES_NAME like '%.html' or RES_NAME like '%.md')
          order by RES_ID) do
      http (concat ('|', cast (_id as varchar), ':', _n, ':', cast (_m as varchar)), ses);
    for (select R.RES_ID as _id, P.PROP_NAME as _n, P.PROP_VALUE as _v
           from WS.WS.SYS_DAV_RES R, WS.WS.SYS_DAV_PROP P
          where R.RES_COL = col_id and (R.RES_NAME like '%.html' or R.RES_NAME like '%.md')
            and P.PROP_PARENT_ID = R.RES_ID and P.PROP_TYPE = 'R'
            and P.PROP_NAME in ('schema:category', 'schema:position', 'weblog:datePublished')
          order by R.RES_ID, P.PROP_NAME) do
      http (concat ('|', cast (_id as varchar), ':', _n, '=', cast (_v as varchar)), ses);
  }
  return md5 (string_output_string (ses));
}
;

CREATE PROCEDURE DB.DBA.WEBLOG_PAGE_CACHE_GET (IN coll VARCHAR, IN page_key VARCHAR, IN fp VARCHAR)
{
  -- exec(), not static SQL, for the reason given in WEBLOG_POST_LIST_TITLE.
  declare body, rows any;
  declare st, msg varchar;
  declare exit handler for sqlstate '*' { return null; };
  body := null;
  st := '00000';
  rows := null;
  exec ('select WPC_BODY from DB.DBA.WEBLOG_PAGE_CACHE where WPC_COLL = ? and WPC_KEY = ? and WPC_FP = ?',
        st, msg, vector (coll, page_key, fp), 1, null, rows);
  if (st = '00000' and rows is not null and length (rows) > 0 and rows[0][0] is not null)
    body := blob_to_string (rows[0][0]);
  return body;
}
;

-- Store a built page; pages built for an older fingerprint are dropped at
-- the same time, so the table only ever holds current pages.
CREATE PROCEDURE DB.DBA.WEBLOG_PAGE_CACHE_PUT (IN coll VARCHAR, IN page_key VARCHAR, IN fp VARCHAR, IN body ANY)
{
  declare st, msg varchar;
  declare exit handler for sqlstate '*' { return 0; };
  st := '00000';
  exec ('delete from DB.DBA.WEBLOG_PAGE_CACHE where WPC_COLL = ? and WPC_FP <> ?', st, msg, vector (coll, fp));
  st := '00000';
  exec ('insert replacing DB.DBA.WEBLOG_PAGE_CACHE (WPC_COLL, WPC_KEY, WPC_FP, WPC_BODY, WPC_AT) values (?, ?, ?, ?, now ())',
        st, msg, vector (coll, page_key, fp, body));
  -- A front page (empty query string, key "<scheme://host>|") also records
  -- the address it was served at, for WEBLOG_PAGE_CACHE_WARM.
  if (st = '00000' and page_key like '%|')
  {
    declare st2, msg2 varchar;
    st2 := '00000';
    exec ('insert soft DB.DBA.WEBLOG_PAGE_CACHE_BASE (WPB_COLL, WPB_BASE) values (?, ?)',
          st2, msg2, vector (coll, subseq (page_key, 0, length (page_key) - 1)));
  }
  return case when st = '00000' then 1 else 0 end;
}
;

-- Rebuild a weblog's cached front page as soon as it goes out of date (a
-- post added, edited or removed; a category, pin or setting changed), so
-- the first visitor after a change gets a cached page too. Run every minute
-- by the scheduled event weblog-page-cache-warm:<collection> that every
-- deploy registers. For each address a front page has been served at, it
-- requests that page when the cache holds no copy for the current
-- fingerprint; the request itself rebuilds and stores it. Cheap when
-- nothing changed (a fingerprint and one lookup); never raises.
CREATE PROCEDURE DB.DBA.WEBLOG_PAGE_CACHE_WARM (IN coll VARCHAR)
{
  declare fp, route, st, msg, report varchar;
  declare bases, hits, hdr any;
  declare i integer;
  declare exit handler for sqlstate '*' { return concat ('warm failed: ', __SQL_MESSAGE); };
  route := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:publicRoute', '');
  if (route = '')
    return 'no public route recorded';
  fp := DB.DBA.WEBLOG_PAGE_FINGERPRINT (coll);
  st := '00000';
  bases := null;
  exec ('select WPB_BASE from DB.DBA.WEBLOG_PAGE_CACHE_BASE where WPB_COLL = ?', st, msg, vector (coll), 50, null, bases);
  if (st <> '00000' or bases is null or length (bases) = 0)
    return 'no front-page address recorded yet';
  report := '';
  for (i := 0; i < length (bases); i := i + 1)
  {
    st := '00000';
    hits := null;
    exec ('select count (*) from DB.DBA.WEBLOG_PAGE_CACHE where WPC_COLL = ? and WPC_KEY = ? and WPC_FP = ?',
          st, msg, vector (coll, concat (bases[i][0], '|'), fp), 1, null, hits);
    if (st = '00000' and hits is not null and hits[0][0] > 0)
      report := concat (report, bases[i][0], ': current; ');
    else
    {
      declare exit handler for sqlstate '*' { report := concat (report, bases[i][0], ': request failed; '); };
      hdr := null;
      http_get (concat (bases[i][0], route), hdr, 'GET', 'User-Agent: weblog-cache-warm\r\n', null, null, 0, 120);
      report := concat (report, bases[i][0], ': rebuilt (', cast (hdr[0] as varchar), '); ');
    }
  }
  return trim (replace (replace (report, '\r', ''), '\n', ''));
}
;

-- The admin dashboard, served by the admin route's dashboard.vsp. The
-- generated dashboard.html stays locked in the admin collection (no world
-- bits); this procedure reads it only for an administrator:
--   * VAL sign-in (when VAL is installed and no Authorization header was
--     sent) -- a browser that is not signed in, or signed in as someone
--     who is not allowed, is sent to VAL's own login page, which comes
--     back here afterwards;
--   * otherwise HTTP Digest against the SQL accounts, as before (scripts,
--     and instances without VAL).
CREATE PROCEDURE DB.DBA.WEBLOG_ADMIN_DASHBOARD_PAGE (IN coll VARCHAR)
{
  declare lines, chk, content any;
  declare admin_coll, realm, uname, who, page, old_tok, returnto, login_url, title, bar, logout_to varchar;
  declare ok, method, pos, gt int;

  lines := http_request_header ();
  realm := concat ('WeblogAdmin:', coll);
  who := null;
  method := 0;

  if (DB.DBA.WEBLOG_VAL_PRESENT () = 1 and http_request_header (lines, 'Authorization', null, null) is null)
  {
    chk := DB.DBA.WEBLOG_VAL_ADMIN_CHECK (coll);
    if (chk[0] = 1)
    {
      who := coalesce (chk[1], chk[2]);
      method := chk[3];
    }
    else if (chk[0] = -1 or strstr (http_request_header (lines, 'Accept', null, ''), 'text/html') is not null)
    {
      -- Browsers go to VAL's login page; with deniedServiceId it offers to
      -- sign in as someone else instead of bouncing straight back here.
      returnto := null;
      {
        declare exit handler for sqlstate '*' { returnto := null; };
        returnto := VAL.DBA.get_full_normalized_requested_url ();
      }
      if (returnto is null) returnto := http_path ();
      title := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:title', '');
      if (title = '') title := 'Weblog';
      login_url := sprintf ('/val/authenticate.vsp?returnto=%U&res=%U&reslabel=%U',
                            returnto, DB.DBA.WEBLOG_ADMIN_RESOURCE (coll), concat (title, ' administration'));
      if (chk[0] = -1 and chk[1] is not null)
        login_url := concat (login_url, sprintf ('&deniedServiceId=%U', chk[1]));
      http_request_status ('HTTP/1.1 302 Found');
      http_header (sprintf ('Location: %s\r\nCache-Control: no-store\r\n', login_url));
      return;
    }
  }

  if (who is null)
  {
    -- Digest: HTTP_AUTH_CHECK_USER answers 401 with the challenge itself.
    ok := DB.DBA.HTTP_AUTH_CHECK_USER (realm, 1, 1, null, 'digest');
    if (ok <> 1) return;
    uname := get_keyword ('username', DB.DBA.vsp_auth_vec (lines), '');
    if (DB.DBA.WEBLOG_ADMIN_IS_OPERATOR (coll, uname) = 0)
    {
      http_request_status ('HTTP/1.1 403 Forbidden');
      http_header ('Content-Type: text/plain; charset=UTF-8\r\nCache-Control: no-store\r\n');
      http ('Forbidden: this account does not administer this weblog.');
      return;
    }
    who := uname;
  }

  admin_coll := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:adminCollection', '');
  if (admin_coll <> '' and subseq (admin_coll, length (admin_coll) - 1) <> '/') admin_coll := admin_coll || '/';
  -- dashboard.html is rebuilt by admin actions, subscriber events and its
  -- optional schedule -- not when a post is published by copying it into
  -- the collection, so a new post was missing from Post Tags & Pinning
  -- (found 2026-10-16). Rebuild it first when any post is newer than it,
  -- or when the post count it lists no longer matches the collection.
  {
    declare dash_mod, newest any;
    declare n_posts, shown integer;
    declare shown_txt varchar;
    dash_mod := null;
    content := null;
    for (select RES_MOD_TIME as _m, RES_CONTENT as _c from WS.WS.SYS_DAV_RES where RES_FULL_PATH = concat (admin_coll, 'dashboard.html')) do
    {
      dash_mod := _m;
      content := _c;
    }
    newest := null;
    n_posts := 0;
    for (select max (RES_MOD_TIME) as _nm, count (*) as _n from WS.WS.SYS_DAV_RES
          where (RES_FULL_PATH like coll || '%.html' or RES_FULL_PATH like coll || '%.md')
            and RES_FULL_PATH = coll || RES_NAME
            and RES_NAME not like '._%' and RES_NAME <> 'index.vsp' and RES_NAME <> 'dashboard.html') do
    {
      newest := _nm;
      n_posts := _n;
    }
    shown := -1;
    if (content is not null)
    {
      shown_txt := regexp_substr ('data-post-count="([0-9]+)"', blob_to_string (content), 1);
      if (shown_txt is not null) shown := atoi (shown_txt);
    }
    if (content is null or (newest is not null and dash_mod is not null and newest > dash_mod) or (shown >= 0 and shown <> n_posts))
    {
      DB.DBA.WEBLOG_NEWSLETTER_TRY_DASHBOARD_REFRESH (coll);
      content := null;
      for (select RES_CONTENT as _c from WS.WS.SYS_DAV_RES where RES_FULL_PATH = concat (admin_coll, 'dashboard.html')) do
        content := _c;
    }
  }
  if (content is null)
  {
    http_request_status ('HTTP/1.1 404 Not Found');
    http_header ('Content-Type: text/plain; charset=UTF-8\r\nCache-Control: no-store\r\n');
    http ('The dashboard has not been generated yet -- run DB.DBA.WEBLOG_DASHBOARD_REFRESH or upgrade.sql.');
    return;
  }
  page := blob_to_string (content);

  if (method > 0)
  {
    -- VAL sign-in: stamp the form token and show who is signed in.
    old_tok := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:adminActionToken', '');
    page := replace (page, concat ('name="admin_token" value="', old_tok, '"'),
                     concat ('name="admin_token" value="', DB.DBA.WEBLOG_ADMIN_CSRF (coll, who), '"'));
    logout_to := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:publicRoute', '/');
    bar := sprintf ('<div style="font:13px/1.4 system-ui,-apple-system,Segoe UI,sans-serif;padding:6px 16px;background:#1f4e79;color:#fff;text-align:right">Signed in as <strong>%V</strong>', who);
    if (method = 1)
      bar := concat (bar, sprintf (' &middot; <a style="color:#fff" href="/val/logout.vsp?returnto=%U">Sign out</a>', logout_to));
    bar := concat (bar, '</div>');
    pos := strstr (page, '<body');
    if (pos is not null)
    {
      gt := strchr (subseq (page, pos), '>');
      if (gt is not null)
        page := concat (subseq (page, 0, pos + gt + 1), bar, subseq (page, pos + gt + 1));
    }
  }
  http_header ('Content-Type: text/html; charset=UTF-8\r\nCache-Control: no-store\r\n');
  http (page);
}
;

-- auth_fn for the admin-action VHOST: VAL sign-in first (see
-- WEBLOG_VAL_ADMIN_CHECK above), else native HTTP Digest (see admin_route/
-- action_route below) -- verified live 2026-09-23 against a real remote
-- instance and locally: three cases confirmed correct (unauthenticated ->
-- 401; authenticated as the collection's configured weblog:adminDavUser ->
-- allowed; authenticated as a DIFFERENT genuinely-valid SQL account that is
-- NOT this collection's admin -> denied). Wraps the native
-- DB.DBA.HP_AUTH_SQL_USER builtin (which does the real Digest verification
-- against Virtuoso's own SYS_USERS credential store -- no hand-rolled
-- crypto here) with a per-collection authorization check on top, since
-- HP_AUTH_SQL_USER alone would accept ANY valid SQL login on the whole
-- instance, not just the one designated as this collection's admin.
--
-- realm is deploy-time-baked as ''WeblogAdmin:<dav_collection>'' (see
-- action_route setup below) specifically so this ONE shared auth_fn can
-- serve every weblog collection deployed on the same instance, each
-- checking against its own weblog:adminDavUser -- auth_fn''s only
-- documented parameter is realm, so encoding the collection identity into
-- that string is the only way to make it collection-aware.
--
-- This REPLACES the old admin_action_token scheme (a shared secret
-- embedded in every dashboard form and thus only as safe as dashboard.html's
-- own DAV-permission gate, which does not reliably enforce on every
-- instance -- confirmed live on a real remote instance: the token was
-- fully readable by an anonymous request). Real Digest credentials checked
-- at the point of action execution have no equivalent single point of
-- failure.
CREATE PROCEDURE DB.DBA.WEBLOG_ADMIN_AUTH_FN (IN realm VARCHAR)
{
  declare ok, sep_pos int;
  declare lines, chk any;
  declare uname, coll varchar;
  declare exit handler for sqlstate '*' { return 0; };

  sep_pos := strchr (realm, ':');
  if (sep_pos is null) return 0;
  coll := subseq (realm, sep_pos + 1, length (realm));
  connection_set ('weblog_admin_csrf', null);
  lines := http_request_header ();

  -- VAL sign-in (session cookie, WebID-TLS, ...) when VAL is installed and
  -- the request carries no Authorization header. Such an action must also
  -- carry the dashboard's form token (see WEBLOG_ADMIN_CSRF); index.vsp
  -- checks it against the value set here.
  if (DB.DBA.WEBLOG_VAL_PRESENT () = 1 and http_request_header (lines, 'Authorization', null, null) is null)
  {
    chk := DB.DBA.WEBLOG_VAL_ADMIN_CHECK (coll);
    if (chk[0] = 1)
    {
      connection_set ('weblog_admin_csrf', DB.DBA.WEBLOG_ADMIN_CSRF (coll, coalesce (chk[1], chk[2])));
      return 1;
    }
    if (chk[0] = -1)
    {
      connection_set ('__val_denied_service_id__', chk[1]);
      http_request_status ('HTTP/1.1 403 Forbidden');
      return 0;
    }
  }

  -- Digest required explicitly: HP_AUTH_SQL_USER takes the scheme from
  -- the route's security level, and on a TLS listener the action route
  -- is sec=>'SSL' (see WEBLOG_LISTENER_TLS_OPTS), which would also
  -- accept Basic.
  ok := DB.DBA.HTTP_AUTH_CHECK_USER (realm, 1, 1, null, 'digest');
  if (ok <> 1) return 0;

  uname := get_keyword ('username', DB.DBA.vsp_auth_vec (lines), '');
  return DB.DBA.WEBLOG_ADMIN_IS_OPERATOR (coll, uname);
}
;

-- Shared, persistent helper: repair "double-encoded UTF-8" corruption in
-- post titles (verified live against a real post: "AI For Creativity —
-- RDF Knowledge Graph" was stored, and served, as "AI For Creativity \xC3
-- \xA2\xC2\x80\xC2\x94 RDF Knowledge Graph" -- the original em dash's UTF-8
-- bytes E2 80 94 had each been read once as Latin-1 and re-encoded as
-- UTF-8). blob_to_string() does not decode UTF-8 at all -- confirmed live
-- it returns raw bytes as a narrow string, one byte per character
-- position, and the browser is what interprets them as UTF-8 given this
-- template's <meta charset="utf-8">. A genuinely correct title's raw bytes
-- therefore look byte-for-byte identical to one "layer" of the corruption
-- wherever it happens to contain a multi-byte UTF-8 character at all --
-- there is no way to tell "raw bytes for one correctly-encoded character"
-- from "raw bytes left over after correctly decoding one layer of double
-- encoding" from the bytes alone. Confirmed live that decoding via
-- charset_recode (s, 'UTF-8', '_WIDE_') -- correct in isolation, verified
-- byte-by-byte -- corrupts an ALREADY-correct title into "?" once the
-- resulting wide string is concatenated into HTML output alongside plain
-- narrow strings and re-serialized; that is not an acceptable trade-off
-- for one known-corrupted title. This instead does a plain byte-sequence
-- replace of specific KNOWN double-encoded "smart punctuation" sequences
-- (the common Word/Google-Docs-paste corruption set: dashes, curly
-- quotes, ellipsis, bullet, trademark, nbsp, copyright, registered) for
-- their correct single-encoded bytes, staying entirely within the same
-- raw-byte narrow-string representation the rest of this template already
-- passes straight through to the browser -- verified live this fixes the
-- corrupted title and leaves an already-correct title's bytes untouched.
CREATE PROCEDURE DB.DBA.WEBLOG_FIX_MOJIBAKE (IN s VARCHAR)
{
  declare pairs any;
  declare i int;
  if (s is null or s = '') return s;
  pairs := vector (
    vector (concat (chr(195),chr(162),chr(194),chr(128),chr(194),chr(148)), concat (chr(226),chr(128),chr(148))), -- em dash —
    vector (concat (chr(195),chr(162),chr(194),chr(128),chr(194),chr(147)), concat (chr(226),chr(128),chr(147))), -- en dash –
    vector (concat (chr(195),chr(162),chr(194),chr(128),chr(194),chr(152)), concat (chr(226),chr(128),chr(152))), -- left single quote '
    vector (concat (chr(195),chr(162),chr(194),chr(128),chr(194),chr(153)), concat (chr(226),chr(128),chr(153))), -- right single quote '
    vector (concat (chr(195),chr(162),chr(194),chr(128),chr(194),chr(156)), concat (chr(226),chr(128),chr(156))), -- left double quote "
    vector (concat (chr(195),chr(162),chr(194),chr(128),chr(194),chr(157)), concat (chr(226),chr(128),chr(157))), -- right double quote "
    vector (concat (chr(195),chr(162),chr(194),chr(128),chr(194),chr(166)), concat (chr(226),chr(128),chr(166))), -- ellipsis …
    vector (concat (chr(195),chr(162),chr(194),chr(128),chr(194),chr(162)), concat (chr(226),chr(128),chr(162))), -- bullet •
    vector (concat (chr(195),chr(162),chr(194),chr(132),chr(194),chr(162)), concat (chr(226),chr(132),chr(162))), -- trademark ™
    vector (concat (chr(195),chr(130),chr(194),chr(160)), concat (chr(194),chr(160))), -- non-breaking space
    vector (concat (chr(195),chr(130),chr(194),chr(169)), concat (chr(194),chr(169))), -- copyright ©
    vector (concat (chr(195),chr(130),chr(194),chr(174)), concat (chr(194),chr(174)))  -- registered ®
  );
  for (i := 0; i < length (pairs); i := i + 1)
    s := replace (s, pairs[i][0], pairs[i][1]);
  return s;
}
;

-- Shared, persistent helper: decode a post title/category/snippet from the
-- raw UTF-8 bytes blob_to_string() returns into a WIDE string, for use as a
-- sprintf('%V', ...) argument. Verified live 2026-09-25: sprintf's %V
-- treats a NARROW string as ISO-8859-1 and re-encodes every byte above 127
-- as UTF-8, so a correct em dash (E2 80 94) was emitted as C3 A2 C2 80 C2 94
-- in every title in the sidebar, post list, hero, and feeds. %V on
-- the decoded WIDE string emits the correct UTF-8 bytes, and sprintf's
-- result is itself a plain narrow string, so nothing downstream ever has to
-- mix wide and narrow values. charset_recode() returns 0 (not a string) on
-- input that is not valid UTF-8 -- in that case fall back to the original
-- string, which %V then correctly treats as Latin-1.
CREATE PROCEDURE DB.DBA.WEBLOG_UTF8_DECODE (IN s ANY)
{
  declare w any;
  if (s is null) return '';
  if (iswidestring (s)) return s;
  if (not isstring (s)) return cast (s as varchar);
  w := charset_recode (s, 'UTF-8', '_WIDE_');
  if (iswidestring (w)) return w;
  return s;
}
;

-- Shared, persistent helper: decode the HTML character references found in
-- a post's <title> so the raw title text can be re-escaped exactly once by
-- sprintf('%V', ...). Handles every numeric reference (&#39; &#x27; &#8212;
-- &#x2014; ...), encoded here as raw UTF-8 bytes to match the rest of the
-- title, plus the common named ones. A malformed or out-of-range numeric
-- reference is left as literal text. &amp; is decoded LAST so that
-- "&amp;#x27;" (literal text "&#x27;") is not decoded twice.
CREATE PROCEDURE DB.DBA.WEBLOG_HTML_UNESCAPE (IN s VARCHAR)
{
  declare ent, digits, enc, alphabet varchar;
  declare cp, i, d, ok, base, guard int;
  if (s is null or not isstring (s) or strchr (s, '&') is null) return s;
  guard := 0;
  ent := regexp_substr ('&#[xX]?[0-9a-fA-F]+;', s, 0);
  while (ent is not null and guard < 500)
  {
    guard := guard + 1;
    digits := lower (subseq (ent, 2, length (ent) - 1));
    base := 10;
    alphabet := '0123456789';
    if (subseq (digits, 0, 1) = 'x')
    {
      base := 16;
      alphabet := '0123456789abcdef';
      digits := subseq (digits, 1);
    }
    ok := 1;
    cp := 0;
    if (length (digits) = 0 or length (digits) > 7)
      ok := 0;
    for (i := 0; ok and i < length (digits); i := i + 1)
    {
      d := locate (subseq (digits, i, i + 1), alphabet) - 1;
      if (d < 0)
        ok := 0;
      else
        cp := cp * base + d;
    }
    if (cp = 0 or cp > 1114111 or (cp >= 55296 and cp <= 57343))
      ok := 0;
    if (ok)
    {
      if (cp < 128)
        enc := chr (cp);
      else if (cp < 2048)
        enc := concat (chr (192 + bit_shift (cp, -6)), chr (128 + bit_and (cp, 63)));
      else if (cp < 65536)
        enc := concat (chr (224 + bit_shift (cp, -12)), chr (128 + bit_and (bit_shift (cp, -6), 63)), chr (128 + bit_and (cp, 63)));
      else
        enc := concat (chr (240 + bit_shift (cp, -18)), chr (128 + bit_and (bit_shift (cp, -12), 63)), chr (128 + bit_and (bit_shift (cp, -6), 63)), chr (128 + bit_and (cp, 63)));
      s := replace (s, ent, enc);
    }
    else
      s := replace (s, ent, concat ('&amp;', subseq (ent, 1)));
    ent := regexp_substr ('&#[xX]?[0-9a-fA-F]+;', s, 0);
  }
  s := replace (s, '&quot;', chr (34));
  s := replace (s, '&apos;', chr (39));
  s := replace (s, '&lt;', '<');
  s := replace (s, '&gt;', '>');
  s := replace (s, '&nbsp;', concat (chr (194), chr (160)));
  s := replace (s, '&middot;', concat (chr (194), chr (183)));
  s := replace (s, '&ndash;', concat (chr (226), chr (128), chr (147)));
  s := replace (s, '&mdash;', concat (chr (226), chr (128), chr (148)));
  s := replace (s, '&lsquo;', concat (chr (226), chr (128), chr (152)));
  s := replace (s, '&rsquo;', concat (chr (226), chr (128), chr (153)));
  s := replace (s, '&ldquo;', concat (chr (226), chr (128), chr (156)));
  s := replace (s, '&rdquo;', concat (chr (226), chr (128), chr (157)));
  s := replace (s, '&hellip;', concat (chr (226), chr (128), chr (166)));
  s := replace (s, '&amp;', '&');
  return s;
}
;

-- ==========================================================================
-- Social and RDFa metadata for a shared post link. A crawler that fetches
-- <route>?post=<file> used to get the weblog's generic title and description
-- and no image, because the post itself sits in an iframe. These helpers read
-- the post's own head and return what a social card needs; index.vsp writes
-- it into the page head (Open Graph, Twitter card) and into an RDFa block.
-- Nothing is invented: every URL comes from the post, made absolute.
-- ==========================================================================

-- Make a URL found in a post absolute. data: and fragment-only values are
-- not shareable, so they return NULL.
CREATE PROCEDURE DB.DBA.WEBLOG_ABS_URL (IN u VARCHAR, IN site_base VARCHAR, IN coll_url VARCHAR)
{
  declare s varchar;
  if (u is null) return null;
  s := trim (DB.DBA.WEBLOG_HTML_UNESCAPE (trim (u)));
  if (s = '') return null;
  if (s like 'data:%' or s like 'javascript:%' or s like '#%' or s like 'mailto:%') return null;
  if (s like 'http://%' or s like 'https://%') return s;
  if (s like '//%') return concat ('https:', s);
  if (s like '/%') return concat (site_base, s);
  return concat (coll_url, s);
}
;

-- The content="..." of the first <meta> whose name or property is k, in
-- either attribute order. Empty string when there is none.
CREATE PROCEDURE DB.DBA.WEBLOG_META_CONTENT (IN html VARCHAR, IN k VARCHAR)
{
  declare v varchar;
  v := regexp_substr (concat ('(?is)<meta[[:space:]][^>]*?(?:name|property)[[:space:]]*=[[:space:]]*"', k, '"[^>]*?content[[:space:]]*=[[:space:]]*"([^"]*)"'), html, 1);
  if (v is null)
    v := regexp_substr (concat ('(?is)<meta[[:space:]][^>]*?content[[:space:]]*=[[:space:]]*"([^"]*)"[^>]*?(?:name|property)[[:space:]]*=[[:space:]]*"', k, '"'), html, 1);
  if (v is null) return '';
  return trim (v);
}
;

-- ISO 8601 timestamp WITH its UTC offset for a stored (zone-less) DAV time.
-- Virtuoso keeps RES_MOD_TIME without a time zone, in the server's local time,
-- so the zone comes from the weblog:timezone collection property:
--   blank or 'UTC' +00:00 (the default)
--   '+HH:MM'      a fixed offset, no summer time
--   'Europe/<c>'  a European city: its standard offset plus one hour from the
--                 last Sunday of March to the last Sunday of October (both
--                 switches at 01:00 UTC), e.g. Europe/Amsterdam = +01:00 / +02:00.
--   'America/<c>' a US or Canadian city (New_York, Chicago, Denver, Los_Angeles,
--                 Toronto ...): standard offset plus one hour from 02:00 local on
--                 the second Sunday of March to 02:00 local on the first Sunday of
--                 November, e.g. America/New_York = -05:00 / -04:00.
-- An unrecognised value is treated as UTC.
CREATE PROCEDURE DB.DBA.WEBLOG_PUBLISHED_ISO (IN dt DATETIME, IN tz VARCHAR := '')
{
  declare z, sgn, cet, wet, eet, use_, usc, usm, usp varchar;
  declare base_min, eu, us, dst, off_min, y, dow, a, b integer;
  declare utc, d_mar, d_oct, t_start, t_end datetime;
  declare exit handler for sqlstate '*'
  {
    return sprintf ('%04d-%02d-%02dT%02d:%02d:%02d', year (dt), month (dt), dayofmonth (dt), hour (dt), minute (dt), second (dt));
  };

  z := lower (trim (coalesce (tz, '')));
  cet := '|europe/amsterdam|europe/andorra|europe/belgrade|europe/berlin|europe/bratislava|europe/brussels|europe/budapest|europe/copenhagen|europe/gibraltar|europe/ljubljana|europe/luxembourg|europe/madrid|europe/malta|europe/monaco|europe/oslo|europe/paris|europe/podgorica|europe/prague|europe/rome|europe/san_marino|europe/sarajevo|europe/skopje|europe/stockholm|europe/tirane|europe/vaduz|europe/vatican|europe/vienna|europe/warsaw|europe/zagreb|europe/zurich|';
  wet := '|europe/dublin|europe/lisbon|europe/london|';
  eet := '|europe/athens|europe/bucharest|europe/helsinki|europe/kiev|europe/kyiv|europe/mariehamn|europe/riga|europe/sofia|europe/tallinn|europe/vilnius|';
  use_ := '|america/new_york|america/detroit|america/toronto|us/eastern|';
  usc := '|america/chicago|america/winnipeg|us/central|';
  usm := '|america/denver|america/edmonton|us/mountain|';
  usp := '|america/los_angeles|america/vancouver|us/pacific|';
  base_min := 0;
  eu := 0;
  us := 0;
  if (length (z) = 6 and (subseq (z, 0, 1) = '+' or subseq (z, 0, 1) = '-') and subseq (z, 3, 4) = ':')
  {
    base_min := atoi (subseq (z, 1, 3)) * 60 + atoi (subseq (z, 4, 6));
    if (subseq (z, 0, 1) = '-') base_min := 0 - base_min;
  }
  else if (strstr (cet, concat ('|', z, '|')) is not null) { base_min := 60; eu := 1; }
  else if (strstr (wet, concat ('|', z, '|')) is not null) { base_min := 0; eu := 1; }
  else if (strstr (eet, concat ('|', z, '|')) is not null) { base_min := 120; eu := 1; }
  else if (strstr (use_, concat ('|', z, '|')) is not null) { base_min := -300; us := 1; }
  else if (strstr (usc, concat ('|', z, '|')) is not null) { base_min := -360; us := 1; }
  else if (strstr (usm, concat ('|', z, '|')) is not null) { base_min := -420; us := 1; }
  else if (strstr (usp, concat ('|', z, '|')) is not null) { base_min := -480; us := 1; }

  dst := 0;
  if (eu = 1)
  {
    -- the stored time is local standard-or-summer time; step back by the
    -- standard offset to compare against the 01:00 UTC switch instants
    utc := dateadd ('minute', 0 - base_min, dt);
    y := year (utc);
    d_mar := stringdate (sprintf ('%d-03-31 01:00:00', y));
    dow := dayofweek (d_mar);
    t_start := dateadd ('day', 0 - (dow - 1), d_mar);
    d_oct := stringdate (sprintf ('%d-10-31 01:00:00', y));
    dow := dayofweek (d_oct);
    t_end := dateadd ('day', 0 - (dow - 1), d_oct);
    if (utc >= t_start and utc < t_end) dst := 1;
  }
  if (us = 1)
  {
    -- the stored time is the local wall clock, so compare it directly with the
    -- 02:00 local switches (the repeated hour on the November switch counts as summer time)
    y := year (dt);
    d_mar := stringdate (sprintf ('%d-03-08 02:00:00', y));
    dow := dayofweek (d_mar);
    t_start := dateadd ('day', mod (8 - dow, 7), d_mar);
    d_oct := stringdate (sprintf ('%d-11-01 02:00:00', y));
    dow := dayofweek (d_oct);
    t_end := dateadd ('day', mod (8 - dow, 7), d_oct);
    if (dt >= t_start and dt < t_end) dst := 1;
  }
  off_min := base_min + dst * 60;
  sgn := '+';
  if (off_min < 0) { sgn := '-'; off_min := 0 - off_min; }
  a := off_min / 60;
  b := mod (off_min, 60);
  return sprintf ('%04d-%02d-%02dT%02d:%02d:%02d%s%02d:%02d', year (dt), month (dt), dayofmonth (dt), hour (dt), minute (dt), second (dt), sgn, a, b);
}
;

-- vector (title, description, image, image_alt, video, video_poster, video_kind)
-- for one post. Text fields come back as wide strings (safe to cut and to
-- escape); URLs are absolute or ''. video_kind is 'file', 'embed' or ''.
CREATE PROCEDURE DB.DBA.WEBLOG_POST_SOCIAL (IN dav_collection VARCHAR, IN filename VARCHAR, IN site_base VARCHAR, IN fallback_title VARCHAR := '')
{
  declare coll, coll_url, content, ttl, dsc, img, alt, vid, poster, vkind, v varchar;
  declare exit handler for sqlstate '*' { return vector (DB.DBA.WEBLOG_UTF8_DECODE (coalesce (fallback_title, '')), '', '', '', '', '', ''); };

  coll := trim (dav_collection);
  if (subseq (coll, length (coll) - 1) <> '/') coll := concat (coll, '/');
  coll_url := concat (site_base, coll);
  content := '';
  -- Cut the blob first: blob_to_string() refuses anything past ~10 MB (SR072).
  for (select blob_to_string (subseq (RES_CONTENT, 0, case when length (RES_CONTENT) > 2000000 then 2000000 else length (RES_CONTENT) end)) as _c
         from WS.WS.SYS_DAV_RES where RES_FULL_PATH = concat (coll, filename)) do
  {
    content := _c;
  }
  if (content is null or content = '')
    return vector (DB.DBA.WEBLOG_UTF8_DECODE (coalesce (fallback_title, '')), '', '', '', '', '', '');

  -- title
  ttl := DB.DBA.WEBLOG_META_CONTENT (content, 'og:title');
  if (ttl = '') ttl := DB.DBA.WEBLOG_META_CONTENT (content, 'twitter:title');
  if (ttl = '')
  {
    v := regexp_substr ('(?is)<title[^>]*>([^<]*)</title>', content, 1);
    if (v is not null) ttl := trim (v);
  }
  if (ttl = '') ttl := coalesce (fallback_title, '');
  ttl := trim (DB.DBA.WEBLOG_HTML_UNESCAPE (ttl));

  -- description
  dsc := DB.DBA.WEBLOG_META_CONTENT (content, 'og:description');
  if (dsc = '') dsc := DB.DBA.WEBLOG_META_CONTENT (content, 'twitter:description');
  if (dsc = '') dsc := DB.DBA.WEBLOG_META_CONTENT (content, 'description');
  if (dsc = '')
  {
    v := regexp_substr ('(?is)<p[^>]*class="[^"]*lede[^"]*"[^>]*>(.*?)</p>', content, 1);
    if (v is not null)
      dsc := trim (regexp_replace (regexp_replace (v, '<[^>]*>', ' ', 1, null), '[[:space:]]+', ' ', 1, null));
  }
  dsc := trim (DB.DBA.WEBLOG_HTML_UNESCAPE (dsc));

  -- image: the post's own declaration first, then what it shows
  img := DB.DBA.WEBLOG_ABS_URL (DB.DBA.WEBLOG_META_CONTENT (content, 'og:image'), site_base, coll_url);
  if (img is null) img := DB.DBA.WEBLOG_ABS_URL (DB.DBA.WEBLOG_META_CONTENT (content, 'og:image:url'), site_base, coll_url);
  if (img is null) img := DB.DBA.WEBLOG_ABS_URL (DB.DBA.WEBLOG_META_CONTENT (content, 'twitter:image'), site_base, coll_url);
  if (img is null) img := DB.DBA.WEBLOG_ABS_URL (DB.DBA.WEBLOG_META_CONTENT (content, 'twitter:image:src'), site_base, coll_url);
  if (img is null)
    img := DB.DBA.WEBLOG_ABS_URL (regexp_substr ('(?is)"image"[[:space:]]*:[[:space:]]*(?:[[][[:space:]]*)?(?:[{][^}]*?"url"[[:space:]]*:[[:space:]]*)?"(https?://[^"]+)"', content, 1), site_base, coll_url);
  if (img is null)
    img := DB.DBA.WEBLOG_ABS_URL (regexp_substr ('(?is)<img[[:space:]][^>]*?src[[:space:]]*=[[:space:]]*"((?![^"]*[.]svg([?#][^"]*)?")(?:https?:)?//[^"]+|/[^"/][^"]*[.](?:png|jpe?g|gif|webp|avif)|[A-Za-z0-9_][^":]*[.](?:png|jpe?g|gif|webp|avif))"', content, 1), site_base, coll_url);
  alt := DB.DBA.WEBLOG_META_CONTENT (content, 'og:image:alt');
  if (alt = '') alt := DB.DBA.WEBLOG_META_CONTENT (content, 'twitter:image:alt');
  alt := trim (DB.DBA.WEBLOG_HTML_UNESCAPE (alt));

  -- video: a declared one, a <video> file, or a YouTube/Vimeo embed
  vkind := '';
  vid := DB.DBA.WEBLOG_ABS_URL (DB.DBA.WEBLOG_META_CONTENT (content, 'og:video:secure_url'), site_base, coll_url);
  if (vid is null) vid := DB.DBA.WEBLOG_ABS_URL (DB.DBA.WEBLOG_META_CONTENT (content, 'og:video'), site_base, coll_url);
  if (vid is not null) vkind := 'file';
  if (vid is null)
  {
    vid := DB.DBA.WEBLOG_ABS_URL (regexp_substr ('(?is)<video[^>]*?[[:space:]]src[[:space:]]*=[[:space:]]*"([^"]+)"', content, 1), site_base, coll_url);
    if (vid is null)
      vid := DB.DBA.WEBLOG_ABS_URL (regexp_substr ('(?is)<video[^>]*>.*?<source[^>]*?src[[:space:]]*=[[:space:]]*"([^"]+)"', content, 1), site_base, coll_url);
    if (vid is not null) vkind := 'file';
  }
  if (vid is null)
  {
    vid := DB.DBA.WEBLOG_ABS_URL (regexp_substr ('(?is)<iframe[^>]*?src[[:space:]]*=[[:space:]]*"((?:https?:)?//(?:www[.])?(?:youtube(?:-nocookie)?[.]com/embed/|player[.]vimeo[.]com/video/)[^"]+)"', content, 1), site_base, coll_url);
    if (vid is not null) vkind := 'embed';
  }
  poster := DB.DBA.WEBLOG_ABS_URL (regexp_substr ('(?is)<video[^>]*?poster[[:space:]]*=[[:space:]]*"([^"]+)"', content, 1), site_base, coll_url);
  if (img is null and poster is not null) img := poster;

  dsc := DB.DBA.WEBLOG_UTF8_DECODE (dsc);
  if (length (dsc) > 300) dsc := concat (subseq (dsc, 0, 297), '...');
  return vector (DB.DBA.WEBLOG_UTF8_DECODE (ttl), dsc, coalesce (img, ''), DB.DBA.WEBLOG_UTF8_DECODE (alt),
                 coalesce (vid, ''), coalesce (poster, ''), vkind);
}
;

-- Head tags for the page: Open Graph, Twitter card and a canonical link for a
-- selected post, or site-level Open Graph for the weblog's own front page.
CREATE PROCEDURE DB.DBA.WEBLOG_POST_HEAD_TAGS (IN soc ANY, IN canonical VARCHAR, IN blog_title VARCHAR, IN blog_desc ANY, IN published VARCHAR, IN is_post INTEGER, IN blog_url VARCHAR)
{
  declare r any;
  declare ttl, dsc, img, alt, vid, vkind, vtype, ext varchar;
  r := '';
  if (is_post = 1 and soc is not null)
  {
    ttl := aref (soc, 0); dsc := aref (soc, 1); img := aref (soc, 2); alt := aref (soc, 3);
    vid := aref (soc, 4); vkind := aref (soc, 6);
    r := concat (r, sprintf ('  <link rel="canonical" href="%V" />\n', canonical));
    r := concat (r, '  <meta property="og:type" content="article" />\n');
    r := concat (r, sprintf ('  <meta property="og:site_name" content="%V" />\n', blog_title));
    r := concat (r, sprintf ('  <meta property="og:url" content="%V" />\n', canonical));
    r := concat (r, sprintf ('  <meta property="og:title" content="%V" />\n', ttl));
    if (length (dsc) > 0) r := concat (r, sprintf ('  <meta property="og:description" content="%V" />\n', dsc));
    if (published <> '') r := concat (r, sprintf ('  <meta property="article:published_time" content="%V" />\n', published));
    if (img <> '')
    {
      r := concat (r, sprintf ('  <meta property="og:image" content="%V" />\n', img));
      if (length (alt) > 0) r := concat (r, sprintf ('  <meta property="og:image:alt" content="%V" />\n', alt));
    }
    if (vid <> '')
    {
      declare vpath varchar;
      declare qpos, dpos integer;
      vpath := vid;
      qpos := strchr (vpath, '?');
      if (qpos is not null) vpath := subseq (vpath, 0, qpos);
      qpos := strchr (vpath, '#');
      if (qpos is not null) vpath := subseq (vpath, 0, qpos);
      dpos := strrchr (vpath, '.');
      ext := '';
      if (dpos is not null) ext := lower (subseq (vpath, dpos + 1));
      vtype := 'video/mp4';
      if (vkind = 'embed') vtype := 'text/html';
      else if (ext = 'webm') vtype := 'video/webm';
      else if (ext = 'ogv') vtype := 'video/ogg';
      else if (ext = 'mov') vtype := 'video/quicktime';
      r := concat (r, sprintf ('  <meta property="og:video" content="%V" />\n', vid));
      r := concat (r, sprintf ('  <meta property="og:video:type" content="%V" />\n', vtype));
    }
    if (img <> '')
      r := concat (r, '  <meta name="twitter:card" content="summary_large_image" />\n');
    else
      r := concat (r, '  <meta name="twitter:card" content="summary" />\n');
    r := concat (r, sprintf ('  <meta name="twitter:title" content="%V" />\n', ttl));
    if (length (dsc) > 0) r := concat (r, sprintf ('  <meta name="twitter:description" content="%V" />\n', dsc));
    if (img <> '')
    {
      r := concat (r, sprintf ('  <meta name="twitter:image" content="%V" />\n', img));
      if (length (alt) > 0) r := concat (r, sprintf ('  <meta name="twitter:image:alt" content="%V" />\n', alt));
    }
  }
  else
  {
    r := concat (r, '  <meta property="og:type" content="website" />\n');
    r := concat (r, sprintf ('  <meta property="og:site_name" content="%V" />\n', blog_title));
    r := concat (r, sprintf ('  <meta property="og:url" content="%V" />\n', blog_url));
    r := concat (r, sprintf ('  <meta property="og:title" content="%V" />\n', blog_title));
    if (length (blog_desc) > 0) r := concat (r, sprintf ('  <meta property="og:description" content="%V" />\n', blog_desc));
    r := concat (r, '  <meta name="twitter:card" content="summary" />\n');
  }
  return r;
}
;

-- RDFa 1.1 for the post shown on the page (schema.org BlogPosting, its image
-- and video as typed objects, and the Blog it belongs to). The meta and link
-- elements carry the data; nothing is displayed.
CREATE PROCEDURE DB.DBA.WEBLOG_POST_RDFA (IN soc ANY, IN canonical VARCHAR, IN blog_title VARCHAR, IN published VARCHAR, IN dav_url VARCHAR, IN blog_url VARCHAR)
{
  declare r any;
  declare ttl, dsc, img, alt, vid, poster, vkind varchar;
  if (soc is null) return '';
  ttl := aref (soc, 0); dsc := aref (soc, 1); img := aref (soc, 2); alt := aref (soc, 3);
  vid := aref (soc, 4); poster := aref (soc, 5); vkind := aref (soc, 6);
  r := sprintf ('<div class="post-rdfa" hidden="hidden" vocab="http://schema.org/" typeof="BlogPosting" resource="%V">', canonical);
  r := concat (r, sprintf ('<meta property="headline" content="%V"/>', ttl));
  if (length (dsc) > 0) r := concat (r, sprintf ('<meta property="description" content="%V"/>', dsc));
  r := concat (r, sprintf ('<link property="url" href="%V"/>', canonical));
  r := concat (r, sprintf ('<link property="mainEntityOfPage" href="%V"/>', canonical));
  r := concat (r, sprintf ('<link property="sameAs" href="%V"/>', dav_url));
  if (published <> '') r := concat (r, sprintf ('<meta property="datePublished" content="%V"/>', published));
  if (img <> '')
  {
    r := concat (r, '<span property="image" typeof="ImageObject">');
    r := concat (r, sprintf ('<link property="contentUrl" href="%V"/><link property="url" href="%V"/>', img, img));
    if (length (alt) > 0) r := concat (r, sprintf ('<meta property="caption" content="%V"/>', alt));
    r := concat (r, '</span>');
  }
  if (vid <> '')
  {
    r := concat (r, '<span property="video" typeof="VideoObject">');
    r := concat (r, sprintf ('<meta property="name" content="%V"/>', ttl));
    if (length (dsc) > 0) r := concat (r, sprintf ('<meta property="description" content="%V"/>', dsc));
    if (vkind = 'embed')
      r := concat (r, sprintf ('<link property="embedUrl" href="%V"/>', vid));
    else
      r := concat (r, sprintf ('<link property="contentUrl" href="%V"/>', vid));
    if (poster <> '') r := concat (r, sprintf ('<link property="thumbnailUrl" href="%V"/>', poster));
    else if (img <> '') r := concat (r, sprintf ('<link property="thumbnailUrl" href="%V"/>', img));
    -- Google requires uploadDate on a VideoObject (Search Console flags it
    -- as a critical issue otherwise); the post's own publication date is
    -- the best date the weblog has for a video embedded in it.
    if (published <> '') r := concat (r, sprintf ('<meta property="uploadDate" content="%V"/>', published));
    r := concat (r, '</span>');
  }
  r := concat (r, sprintf ('<span property="isPartOf" typeof="Blog" resource="%V"><meta property="name" content="%V"/></span>', blog_url, blog_title));
  r := concat (r, '</div>');
  return r;
}
;

-- Escape a value for a JSON string inside an inline <script>. < > & are written
-- as \u escapes so a title or description can never close the script element.
CREATE PROCEDURE DB.DBA.WEBLOG_JSON_ESC (IN s ANY)
{
  declare r any;
  if (s is null) return '';
  r := s;
  -- replace() needs its patterns to match the string's width: work on UTF-8 bytes
  if (iswidestring (r)) r := charset_recode (r, '_WIDE_', 'UTF-8');
  r := replace (r, '\\', '\\\\');
  r := replace (r, '"', '\\"');
  r := replace (r, chr (10), '\\n');
  r := replace (r, chr (13), '\\r');
  r := replace (r, chr (9), '\\t');
  r := replace (r, '<', '\\u003c');
  r := replace (r, '>', '\\u003e');
  r := replace (r, '&', '\\u0026');
  return r;
}
;

-- JSON-LD for the post shown on the page: the same schema.org BlogPosting,
-- ImageObject, VideoObject and Blog that WEBLOG_POST_RDFA writes as RDFa, so
-- a consumer of either gets the same graph. IRI values are {"@id": ...}.
CREATE PROCEDURE DB.DBA.WEBLOG_POST_JSONLD (IN soc ANY, IN canonical VARCHAR, IN blog_title VARCHAR, IN published VARCHAR, IN dav_url VARCHAR, IN blog_url VARCHAR)
{
  declare r any;
  declare ttl, dsc, img, alt, vid, poster, vkind varchar;
  if (soc is null) return '';
  ttl := aref (soc, 0); dsc := aref (soc, 1); img := aref (soc, 2); alt := aref (soc, 3);
  vid := aref (soc, 4); poster := aref (soc, 5); vkind := aref (soc, 6);
  r := '  <script type="application/ld+json">{"@context":{"@vocab":"http://schema.org/","@language":"en"},"@type":"BlogPosting"';
  r := concat (r, ',"@id":"', DB.DBA.WEBLOG_JSON_ESC (canonical), '"');
  r := concat (r, ',"url":{"@id":"', DB.DBA.WEBLOG_JSON_ESC (canonical), '"}');
  r := concat (r, ',"mainEntityOfPage":{"@id":"', DB.DBA.WEBLOG_JSON_ESC (canonical), '"}');
  r := concat (r, ',"sameAs":{"@id":"', DB.DBA.WEBLOG_JSON_ESC (dav_url), '"}');
  r := concat (r, ',"headline":"', DB.DBA.WEBLOG_JSON_ESC (ttl), '"');
  if (length (dsc) > 0) r := concat (r, ',"description":"', DB.DBA.WEBLOG_JSON_ESC (dsc), '"');
  if (published <> '') r := concat (r, ',"datePublished":"', DB.DBA.WEBLOG_JSON_ESC (published), '"');
  if (img <> '')
  {
    r := concat (r, ',"image":{"@type":"ImageObject","contentUrl":{"@id":"', DB.DBA.WEBLOG_JSON_ESC (img), '"},"url":{"@id":"', DB.DBA.WEBLOG_JSON_ESC (img), '"}');
    if (length (alt) > 0) r := concat (r, ',"caption":"', DB.DBA.WEBLOG_JSON_ESC (alt), '"');
    r := concat (r, '}');
  }
  if (vid <> '')
  {
    r := concat (r, ',"video":{"@type":"VideoObject","name":"', DB.DBA.WEBLOG_JSON_ESC (ttl), '"');
    if (length (dsc) > 0) r := concat (r, ',"description":"', DB.DBA.WEBLOG_JSON_ESC (dsc), '"');
    if (vkind = 'embed')
      r := concat (r, ',"embedUrl":{"@id":"', DB.DBA.WEBLOG_JSON_ESC (vid), '"}');
    else
      r := concat (r, ',"contentUrl":{"@id":"', DB.DBA.WEBLOG_JSON_ESC (vid), '"}');
    if (poster <> '') r := concat (r, ',"thumbnailUrl":{"@id":"', DB.DBA.WEBLOG_JSON_ESC (poster), '"}');
    else if (img <> '') r := concat (r, ',"thumbnailUrl":{"@id":"', DB.DBA.WEBLOG_JSON_ESC (img), '"}');
    if (published <> '') r := concat (r, ',"uploadDate":"', DB.DBA.WEBLOG_JSON_ESC (published), '"');
    r := concat (r, '}');
  }
  r := concat (r, ',"isPartOf":{"@type":"Blog","@id":"', DB.DBA.WEBLOG_JSON_ESC (blog_url), '","name":"', DB.DBA.WEBLOG_JSON_ESC (blog_title), '"}');
  r := concat (r, '}</script>', chr (10));
  return r;
}
;

-- Shared, persistent helper: read a custom WebDAV property set on a
-- COLLECTION resource (not a post), the config mechanism for weblog:skin,
-- weblog:newsletterEnabled and friends. Falls back to default_val when the
-- collection resource or the property is missing/blank.
CREATE PROCEDURE DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (IN dav_collection VARCHAR, IN in_prop_name VARCHAR, IN default_val VARCHAR)
{
  declare coll VARCHAR;
  declare v ANY;

  coll := trim (dav_collection);
  if (subseq (coll, length (coll) - 1) <> '/') coll := coll || '/';
  v := null;
  -- A collection is a row in WS.WS.SYS_DAV_COL (COL_ID / PROP_TYPE='C'),
  -- NOT in WS.WS.SYS_DAV_RES (RES_ID / PROP_TYPE='R', which only holds
  -- files) -- do not copy the per-post schema:category/position lookup
  -- pattern here, it silently matches zero rows against a collection path.
  for (select P.PROP_VALUE as _v
         from WS.WS.SYS_DAV_COL C, WS.WS.SYS_DAV_PROP P
        where C.COL_FULL_PATH = coll
          and P.PROP_PARENT_ID = C.COL_ID
          and P.PROP_TYPE = 'C'
          and P.PROP_NAME = in_prop_name) do
  {
    v := _v;
  }
  if (v is null or not isstring (v) or trim (cast (v as varchar)) = '')
    return default_val;
  return trim (cast (v as varchar));
}
;

-- TLS options of a listener that is defined in the database (e.g. a :443
-- listener set up in Conductor), read from one of its own SSL rows; null for
-- the ini-defined listeners ('*ini*', '*sslini*') and for plain-HTTP ones.
-- Every route defined on such a listener must itself be sec=>'SSL' AND carry
-- these options: at startup DB.DBA.VHOST_UPGRADE logs "Wrong record in
-- virtual hosts config, operator attention required." for any :443 row that
-- is not SSL or has no https_key -- which the weblog routes triggered on
-- www.openlinksw.com (2026-09-29): /weblog-action was sec=>'digest' there.
CREATE PROCEDURE DB.DBA.WEBLOG_LISTENER_TLS_OPTS (IN lh VARCHAR)
{
  declare keys, o, res any;
  declare i int;
  if (lh is null or lh = '' or lh = '*ini*' or lh = '*sslini*') return null;
  -- Only a listener Virtuoso itself records as SSL (HL_TYPE 1) qualifies. A
  -- plain listener can still carry a route that was marked SSL with TLS
  -- options copied in (www.openlinksw.com's data.openlinksw.com :80 did);
  -- trusting such a row made the deploy try to turn :80 into an SSL
  -- listener, which failed with SR197 halfway through (2026-09-29).
  if (not exists (select 1 from DB.DBA.SYS_HTTP_LISTENERS where HL_INTERFACE = lh and HL_TYPE = 1)) return null;
  keys := vector ('https_key', 'https_cert', 'https_cv', 'https_protocols', 'https_cipher_list', 'https_dhparam',
                  'https_ecdh_curve', 'https_extra_chain_certificates', 'https_verify', 'https_cv_depth');
  for (select HP_AUTH_OPTIONS as _o from DB.DBA.HTTP_PATH
        where HP_LISTEN_HOST = lh and upper (HP_SECURITY) = 'SSL'
        order by case when HP_LPATH = '/' then 0 else 1 end) do
  {
    o := deserialize (_o);
    if (isvector (o) and get_keyword ('https_key', o) is not null)
    {
      res := vector ();
      for (i := 0; i < length (keys); i := i + 1)
        if (get_keyword (keys[i], o) is not null)
          res := vector_concat (res, vector (keys[i], get_keyword (keys[i], o)));
      return res;
    }
  }
  return null;
}
;

CREATE PROCEDURE DB.DBA.WEBLOG_DAV_DEPLOY_SKINNED
  (
    IN dav_collection VARCHAR,
    IN public_route VARCHAR,
    IN weblog_title VARCHAR := 'WebDAV Weblog',
    IN weblog_tagline VARCHAR := 'A configurable, skinnable weblog view of a WebDAV folder.',
    IN default_skin VARCHAR := 'classic',
    IN dav_user VARCHAR := 'dba',
    IN admin_collection VARCHAR := null,
    IN admin_host VARCHAR := null,
    IN admin_listener VARCHAR := null,
    IN tagline_link_url VARCHAR := null,
    IN tagline_link_text VARCHAR := null,
    IN allow_template_overwrite INTEGER := 0,
    IN tagline_help_term VARCHAR := null,
    IN tagline_help_text VARCHAR := null
  )
{
  declare rc any;
  declare coll, route, index_path, admin_route, action_route, action_realm VARCHAR;
  declare admin_coll, admin_lpath, admin_lhost, uriqa_host, ssl_port VARCHAR;
  declare operator_gid, owner_uid, admin_col_id int;
  declare dashboard_status VARCHAR;
  declare val_present int;
  declare action_opts any;
  declare index_content VARCHAR;
  declare index_stream any;

  coll := trim (dav_collection);
  if (subseq (coll, length (coll) - 1) <> '/') coll := coll || '/';
  route := trim (public_route);
  if (subseq (route, length (route) - 1) <> '/') route := route || '/';
  if (default_skin <> 'editorial') default_skin := 'classic';

  -- The visible masthead tagline is built HERE, at deploy time, as
  -- finished HTML, and index.vsp emits it verbatim. It is escaped by
  -- plain replace() so its raw UTF-8 bytes (e.g. an em dash) pass
  -- through unchanged: sprintf('%V', ...) at request time re-encodes a
  -- narrow UTF-8 string as if it were Latin-1 (the same double-encoding
  -- that garbled post titles), and an embedded raw <a> would be escaped
  -- into literal text. Optional extras: a trailing link
  -- (tagline_link_url/_text) and a help tooltip on one phrase
  -- (tagline_help_term/_text, e.g. "Data Spaces"). RSS <description>
  -- and <meta name="description"> keep using weblog_tagline as plain text.
  declare tagline_link_html, tagline_html VARCHAR;
  tagline_link_html := '';
  if (tagline_link_url is not null and trim (tagline_link_url) <> ''
      and tagline_link_text is not null and trim (tagline_link_text) <> '')
    tagline_link_html := concat (' <a href="',
      replace (replace (replace (replace (replace (trim (tagline_link_url), '&', '&amp;'), '<', '&lt;'), '>', '&gt;'), '"', '&quot;'), '''', '&#39;'),
      '" target="_top" rel="noopener noreferrer">',
      replace (replace (replace (replace (replace (trim (tagline_link_text), '&', '&amp;'), '<', '&lt;'), '>', '&gt;'), '"', '&quot;'), '''', '&#39;'),
      '</a>');
  -- Backslash is escaped too: the result is spliced into a quoted
  -- string literal in index.vsp's own source.
  tagline_html := replace (replace (replace (replace (replace (replace (coalesce (weblog_tagline, ''),
    '&', '&amp;'), '<', '&lt;'), '>', '&gt;'), '"', '&quot;'), '''', '&#39;'), chr (92), '&#92;');
  if (tagline_help_term is not null and trim (tagline_help_term) <> ''
      and tagline_help_text is not null and trim (tagline_help_text) <> '')
  {
    declare term_esc, help_esc VARCHAR;
    declare term_pos int;
    term_esc := replace (replace (replace (replace (replace (replace (trim (tagline_help_term),
      '&', '&amp;'), '<', '&lt;'), '>', '&gt;'), '"', '&quot;'), '''', '&#39;'), chr (92), '&#92;');
    help_esc := replace (replace (replace (replace (replace (replace (trim (tagline_help_text),
      '&', '&amp;'), '<', '&lt;'), '>', '&gt;'), '"', '&quot;'), '''', '&#39;'), chr (92), '&#92;');
    term_pos := strstr (tagline_html, term_esc);
    if (term_pos is not null)
      tagline_html := concat (subseq (tagline_html, 0, term_pos),
        '<span class="term-help" title="', help_esc, '">', term_esc, '</span>',
        subseq (tagline_html, term_pos + length (term_esc)));
  }
  tagline_html := concat (tagline_html, tagline_link_html);

  index_path := coll || 'index.vsp';
  -- Admin route: serves the STATIC dashboard.html (refreshed by
  -- DB.DBA.WEBLOG_DASHBOARD_REFRESH) from a SEPARATE admin collection, never
  -- from the public blog collection -- anything inside the public
  -- collection inherits whatever makes it public (on UB an ACL on the blog
  -- collection overrode the file's own 000 world bits, leaving subscriber
  -- PII anonymously readable at /DAV/.../dashboard.html). The admin
  -- collection is owned by dav_user, grouped to the WEBLOG_OPERATOR role,
  -- with no world bits, so the raw DAV path and the admin route both
  -- require Digest auth as the owner or a role member.
  admin_route := concat (subseq (route, 0, length (route) - 1), '-admin/');
  admin_lpath := subseq (admin_route, 0, length (admin_route) - 1);

  -- Admin collection resolution: explicit argument, else the location
  -- recorded by a previous deploy, else the suggested default -- an
  -- aunt/uncle of the blog collection (sibling of its parent), so it sits
  -- outside the public parent's subtree too:
  --   /DAV/demos/daas/  ->  /DAV/demos-daas-admin/
  admin_coll := trim (coalesce (admin_collection, ''));
  if (admin_coll = '')
    admin_coll := trim (DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:adminCollection', ''));
  if (admin_coll = '')
  {
    declare trimmed, blog_name, parent_path, parent_name, grand_path VARCHAR;
    declare p1, p2 int;
    trimmed := subseq (coll, 0, length (coll) - 1);
    p1 := strrchr (trimmed, '/');
    parent_path := subseq (trimmed, 0, p1);
    blog_name := subseq (trimmed, p1 + 1);
    p2 := strrchr (parent_path, '/');
    grand_path := subseq (parent_path, 0, p2 + 1);
    parent_name := subseq (parent_path, p2 + 1);
    if (p2 is null or grand_path not like '/DAV/%')
      signal ('22023', sprintf ('Cannot derive a default admin collection for %s (it has no grandparent under /DAV/) -- pass admin_collection explicitly.', coll));
    admin_coll := concat (grand_path, parent_name, '-', blog_name, '-admin/');
  }
  if (subseq (admin_coll, length (admin_coll) - 1) <> '/') admin_coll := admin_coll || '/';
  if (admin_coll not like '/DAV/%')
    signal ('22023', sprintf ('Admin collection %s must be a DAV path under /DAV/.', admin_coll));
  if (admin_coll = coll or admin_coll like concat (coll, '%'))
    signal ('22023', sprintf ('Admin collection %s must be outside the public blog collection %s.', admin_coll, coll));

  -- The admin route is defined only on a TLS listener, with sec=>'SSL' --
  -- never on plain HTTP.
  -- Host: admin_host (the host of the blog's own public URL -- pass it when
  -- deploying from a prompt that names the blog URL), else [URIQA]
  -- DefaultHost. Any :port suffix is dropped.
  uriqa_host := trim (coalesce (admin_host, ''));
  if (uriqa_host = '')
  {
    uriqa_host := cfg_item_value (virtuoso_ini_path (), 'URIQA', 'DefaultHost');
    if (not isstring (uriqa_host)) uriqa_host := '';
    uriqa_host := trim (uriqa_host);
  }
  if (strrchr (uriqa_host, ':') is not null) uriqa_host := subseq (uriqa_host, 0, strrchr (uriqa_host, ':'));
  -- TLS listener: admin_listener (e.g. ':443'), else the ini's
  -- [HTTPServer] SSLPort, else an existing ':443' listener. Instances whose
  -- TLS listener is defined in Conductor rather than in virtuoso.ini (UB)
  -- have no SSLPort, so the ini alone is not enough.
  ssl_port := trim (coalesce (admin_listener, ''));
  if (ssl_port = '')
  {
    ssl_port := cfg_item_value (virtuoso_ini_path (), 'HTTPServer', 'SSLPort');
    if (not isstring (ssl_port)) ssl_port := '';
    ssl_port := trim (ssl_port);
  }
  if (ssl_port = '' and (select count (*) from DB.DBA.HTTP_PATH where HP_LISTEN_HOST = ':443') > 0)
    ssl_port := '443';
  if (strrchr (ssl_port, ':') is not null) ssl_port := subseq (ssl_port, strrchr (ssl_port, ':') + 1);
  if (uriqa_host = '')
    signal ('42000', 'Cannot determine the admin route host: pass admin_host (the blog URL''s host) or set [URIQA] DefaultHost.');
  if (ssl_port = '')
    signal ('42000', 'Cannot find a TLS listener for the admin route: pass admin_listener (e.g. '':443''), set [HTTPServer] SSLPort, or define a :443 listener.');
  admin_lhost := concat (':', ssl_port);

  -- Action route: a SEPARATE VHOST pointing at the SAME collection, SAME
  -- def_page='index.vsp' file as the public route -- multiple VHOSTs can
  -- share one physical DAV resource, so this reuses the existing
  -- admin_action dispatcher code unchanged, just reached through a
  -- DIFFERENT URL with native HTTP Digest required in front of it (see
  -- DB.DBA.WEBLOG_ADMIN_AUTH_FN above). Verified live 2026-09-23: unlike
  -- the admin_route/dashboard.html case, gating index.vsp this way does NOT
  -- hit the "restrictive permissions break VSP execution" problem, because
  -- the gate is VHOST-level auth_fn, not a resource permission bit -- the
  -- underlying index.vsp resource keeps its normal, permissive permissions
  -- (it must stay world-executable for the public route to keep serving
  -- the blog) and executes completely normally once auth_fn allows the
  -- request through.
  action_route := concat (subseq (route, 0, length (route) - 1), '-action/');
  action_realm := concat ('WeblogAdmin:', coll);

  -- VAL (a full ACL/OAuth/session VAD package -- confirmed present on some
  -- but not all target instances) gets an optional, nicer login experience
  -- layered on TOP of the real auth_fn gate above, never instead of it:
  -- when detected, 401/403 responses on the action route redirect to VAL's
  -- own login dialog (/val/authenticate.vsp) instead of a bare browser
  -- Digest popup. auth_fn + sec=''digest'' remains the actual security
  -- boundary either way -- VAL''s own login page was found live 2026-09-23
  -- to not reliably complete an anonymous login flow on every instance, so
  -- it is never relied on as the sole gate.
  val_present := 0;
  {
    declare exit handler for sqlstate '*' { val_present := 0; };
    if ((select count (*) from DB.DBA.HTTP_PATH where HP_LPATH = '/val') > 0)
      val_present := 1;
  }
  if (val_present = 1)
    action_opts := vector ('browse_sheet', '', 'noinherit', 'yes', '401_page', '/val/authenticate.vsp', '403_page', '/val/authenticate.vsp');
  else
    action_opts := vector ('browse_sheet', '', 'noinherit', 'yes');

  -- VAL ACL scope for weblog administration (see WEBLOG_VAL_ADMIN_CHECK):
  -- rules in it grant oplacl:Write on DB.DBA.WEBLOG_ADMIN_RESOURCE (coll).
  -- No default access.
  if (val_present = 1)
  {
    declare exit handler for sqlstate '*' { ; };
    exec ('sparql prefix oplacl: <http://www.openlinksw.com/ontology/acl#> prefix rdfs: <http://www.w3.org/2000/01/rdf-schema#> insert into <urn:virtuoso:val:acl:schema> { <urn:virtuoso:val:scopes:weblog> a oplacl:Scope ; rdfs:label "Weblog administration" ; rdfs:comment "ACL rules granting oplacl:Write on urn:virtuoso:access:weblog:{DAV collection} let that identity administer the weblog." ; oplacl:hasApplicableAccess oplacl:Write . }');
  }

  index_content := '<?vsp
  -- Weblog-style index of {{DAV_COLLECTION}} -- multi-skin, config-driven.
  declare all_rows, pinned_posts, posts, html_stems, category_seen, category_keys, facet_key, facet_value any;
  declare n, idx, i, has_categories, filter_active, post_selected, all_count, ck, facet_count int;
  declare sel, q, ft_q, from_date, to_date, selected_category, category_cloud, facet_category, facet_active varchar;
  declare q_param, from_param, to_param, category_param, skin_param any;
  declare months any;
  declare feed_param any;
  declare feed_type, skin, newsletter_enabled, site_base varchar;

  months := vector (''January'',''February'',''March'',''April'',''May'',''June'',
                    ''July'',''August'',''September'',''October'',''November'',''December'');
  q := '''';
  ft_q := '''';
  from_date := '''';
  to_date := '''';
  selected_category := '''';
  feed_type := '''';
  q_param := http_param (''q'');
  from_param := http_param (''from'');
  to_param := http_param (''to'');
  category_param := http_param (''category'');
  feed_param := http_param (''feed'');
  skin_param := http_param (''skin'');
  if (not isstring (feed_param)) feed_param := http_param (''a'');
  if (isstring (q_param)) q := trim (q_param);
  if (isstring (from_param)) from_date := trim (from_param);
  if (isstring (to_param)) to_date := trim (to_param);
  if (isstring (category_param)) selected_category := trim (category_param);
  if (isstring (feed_param)) feed_type := lower (trim (feed_param));
  if (q <> '''') ft_q := concat (''"'', replace (q, ''"'', '' ''), ''"'');
  filter_active := 0;
  if (q <> '''' or from_date <> '''' or to_date <> '''' or selected_category <> '''') filter_active := 1;
  category_seen := dict_new (101);
  category_cloud := '''';
  has_categories := 0;
  all_count := 0;

  -- Skin resolution: ?skin= override, else weblog:skin collection property, else the deploy default.
  skin := '''';
  if (isstring (skin_param)) skin := lower (trim (skin_param));
  if (skin <> ''classic'' and skin <> ''editorial'')
    skin := lower (DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (''{{DAV_COLLECTION}}'', ''weblog:skin'', ''{{DEFAULT_SKIN}}''));
  if (skin <> ''classic'' and skin <> ''editorial'')
    skin := ''{{DEFAULT_SKIN}}'';

  -- Newsletter footer band: only rendered when explicitly enabled.
  newsletter_enabled := lower (DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (''{{DAV_COLLECTION}}'', ''weblog:newsletterEnabled'', ''false''));

  -- Best-effort absolute site base (scheme://host) for feed <link>/<guid>
  -- values and the WebDAV permalink. Falls back to the public route alone
  -- (relative) if request headers are unavailable.
  -- Confirmed live this was silently broken: http_request_header(req_lines,
  -- ''Host'', '''', '''') -- a 4-arg keyword-lookup call -- returns empty even
  -- though the Host header genuinely is present at req_lines[1] (verified
  -- with a standalone probe page); scanning the raw lines for a literal
  -- ''Host:'' prefix instead works. Scheme was also always hardcoded to
  -- ''http://'' regardless of the actual request -- is_https_ctx() (the
  -- same native builtin OAUTH2.DBA.check_https_ctx wraps) correctly
  -- reports 0/1 for a real HTTP vs HTTPS request, verified live both ways.
  site_base := '''';
  {
    declare exit handler for sqlstate ''*'' { site_base := ''''; };
    declare req_lines any;
    declare req_host, scheme varchar;
    declare li int;
    req_lines := http_request_header ();
    req_host := '''';
    for (li := 0; li < length (req_lines); li := li + 1)
    {
      declare line varchar;
      line := cast (aref (req_lines, li) as varchar);
      if (line like ''Host:%'')
        -- trim() only strips spaces, not the carriage-return/linefeed each
        -- raw header line ends with (confirmed live: the extracted host
        -- otherwise ends with a literal newline, breaking every URL built
        -- from site_base with a line break between host and path).
        req_host := trim (replace (replace (subseq (line, 5, length (line)), chr (13), ''''), chr (10), ''''));
    }
    scheme := case when is_https_ctx () then ''https://'' else ''http://'' end;
    if (req_host <> '''')
      site_base := concat (scheme, req_host);
  }

  -- Serve a sibling resource''s raw content via ?raw=<filename>. This has to
  -- be a query param, not the request PATH: this VHOST has def_page=index.vsp,
  -- and Virtuoso''s def_page dispatch overrides EVERY path under the route
  -- regardless of is_brws or whether the path names a real file (confirmed
  -- live: http_path() reports ".../<anything>/index.vsp" for every request,
  -- and a sibling VHOST without def_page 401s even world-readable files) --
  -- there is no way to reach an individual DAV resource by its own path
  -- under this route. Binary-safe: passes the BLOB straight to http(), no
  -- blob_to_string(). When the requested file is HTML, its own sibling
  -- asset references (a <video src="clip.mp4">, <img src="pic.jpg">, plain
  -- relative URLs a post author wrote with no knowledge of this routing
  -- constraint) are rewritten to go through this same ?raw= mechanism,
  -- since those requests would otherwise hit the same def_page catch-all.
  {
    declare raw_param any;
    declare raw_name, raw_ext, raw_ctype varchar;
    declare raw_content, raw_mod any;
    declare raw_found int;

    raw_param := http_param (''raw'');
    if (isstring (raw_param) and trim (raw_param) <> '''')
    {
      raw_name := trim (raw_param);
      raw_found := 0;
      raw_content := null;
      if (strchr (raw_name, ''/'') is null and raw_name not like ''._%'' and raw_name <> ''index.vsp'' and raw_name <> ''newsletter.vsp'')
      {
        for (select RES_CONTENT as _c, RES_MOD_TIME as _m from WS.WS.SYS_DAV_RES where RES_FULL_PATH = concat (''{{DAV_COLLECTION}}'', raw_name)) do
        {
          raw_found := 1;
          raw_content := _c;
          raw_mod := _m;
        }
      }
      if (raw_found = 0)
      {
        http_header (''Status: 404 Not Found\r\nContent-Type: text/plain; charset=UTF-8\r\n'');
        http (''Not found.'');
        return;
      }
      raw_ext := lower (subseq (raw_name, strrchr (raw_name, ''.'') + 1));
      raw_ctype := case raw_ext
        when ''html'' then ''text/html; charset=UTF-8''
        when ''htm''  then ''text/html; charset=UTF-8''
        when ''md''   then ''text/plain; charset=UTF-8''
        when ''txt''  then ''text/plain; charset=UTF-8''
        when ''css''  then ''text/css''
        when ''js''   then ''application/javascript''
        when ''json'' then ''application/json''
        when ''mp4''  then ''video/mp4''
        when ''webm'' then ''video/webm''
        when ''mov''  then ''video/quicktime''
        when ''mp3''  then ''audio/mpeg''
        when ''wav''  then ''audio/wav''
        when ''jpg''  then ''image/jpeg''
        when ''jpeg'' then ''image/jpeg''
        when ''png''  then ''image/png''
        when ''gif''  then ''image/gif''
        when ''svg''  then ''image/svg+xml''
        when ''webp'' then ''image/webp''
        when ''pdf''  then ''application/pdf''
        else ''application/octet-stream''
      end;
      -- Every ?raw= response carries an ETag (a browser revalidates and gets
      -- 304 Not Modified while nothing changed), and a page rewrite is cached
      -- in WEBLOG_PAGE_CACHE under its own key. The rewrite used to loop over
      -- every file anywhere under the folder (about 1,100 on the URIBurner
      -- weblog, most in post asset subfolders) running replace() over the
      -- whole page each time: 20 to 54 s for an 866 KB post (2026-12-04).
      -- It now considers only files directly in the folder (the only ones
      -- ?raw= serves), found by the indexed RES_COL, and replaces only names
      -- the page actually contains.
      {
        declare raw_etag, raw_inm, raw_sig, raw_cached, raw_cache_coll varchar;
        declare raw_col_id, sib_ses any;
        raw_col_id := DB.DBA.DAV_SEARCH_ID (''{{DAV_COLLECTION}}'', ''C'');
        sib_ses := string_output ();
        http (concat (raw_name, ''|'', cast (raw_mod as varchar)), sib_ses);
        if ((raw_ext = ''html'' or raw_ext = ''htm'') and length (raw_content) < 9000000 and isinteger (raw_col_id))
        {
          for (select RES_NAME as _sib from WS.WS.SYS_DAV_RES where RES_COL = raw_col_id order by RES_NAME) do
            http (concat (''|'', _sib), sib_ses);
        }
        raw_sig := md5 (string_output_string (sib_ses));
        raw_etag := concat (''"raw-'', raw_sig, ''"'');
        raw_inm := http_request_header (http_request_header (), ''If-None-Match'', null, null);
        if (isstring (raw_inm) and raw_inm = raw_etag)
        {
          http_request_status (''HTTP/1.1 304 Not Modified'');
          http_header (concat (''ETag: '', raw_etag, ''\r\nCache-Control: no-cache\r\n''));
          return;
        }
        http_header (concat (''Content-Type: '', raw_ctype, ''\r\nETag: '', raw_etag, ''\r\nCache-Control: no-cache\r\n''));
        -- A page past ~9 MB cannot be turned into a string for the sibling-link
        -- rewrite (SR072); it is streamed unchanged instead.
        if ((raw_ext = ''html'' or raw_ext = ''htm'') and length (raw_content) < 9000000)
        {
          declare html_text varchar;
          raw_cache_coll := concat (''{{DAV_COLLECTION}}#raw:'', raw_name);
          raw_cached := null;
          {
            declare exit handler for sqlstate ''*'' { raw_cached := null; };
            raw_cached := DB.DBA.WEBLOG_PAGE_CACHE_GET (raw_cache_coll, raw_name, raw_sig);
          }
          if (raw_cached is not null)
          {
            http (raw_cached);
            return;
          }
          html_text := blob_to_string (raw_content);
          if (isinteger (raw_col_id))
          {
            for (select RES_NAME as _sib from WS.WS.SYS_DAV_RES
                  where RES_COL = raw_col_id
                    and RES_NAME <> raw_name
                    and RES_NAME <> ''index.vsp''
                    and RES_NAME <> ''newsletter.vsp''
                    and RES_NAME not like ''._%'') do
            {
              if (strstr (html_text, concat (''"'', _sib, ''"'')) is not null)
                html_text := replace (html_text, concat (''"'', _sib, ''"''), concat (''"{{PUBLIC_ROUTE}}?raw='', _sib, ''"''));
            }
          }
          http (html_text);
          {
            declare exit handler for sqlstate ''*'' { ; };
            DB.DBA.WEBLOG_PAGE_CACHE_PUT (raw_cache_coll, raw_name, raw_sig, html_text);
          }
        }
        else
        {
          http (raw_content);
        }
      }
      return;
    }
  }

  -- Admin actions (send digest now, change the digest interval), gated by
  -- REAL native HTTP Digest authentication -- checked at the ACTION ROUTE''s
  -- VHOST level (is_dav=1, def_page=index.vsp -- the SAME physical file as
  -- the public route, reached through a DIFFERENT, auth_fn-protected URL)
  -- via DB.DBA.WEBLOG_ADMIN_AUTH_FN, which verifies genuine SQL credentials
  -- against Virtuoso''s own credential store AND that the authenticated
  -- account matches this collection''s configured weblog:adminDavUser --
  -- see that procedure''s own comments for the full verification history.
  -- This REPLACES a previous design (a shared admin_action_token embedded
  -- in every dashboard form) that was found live to be readable by an
  -- anonymous request whenever the admin dashboard''s own DAV-permission
  -- gate failed to enforce -- which happened on a real remote instance.
  --
  -- Because the public route and the action route both execute this SAME
  -- index.vsp file, a request MUST be explicitly confirmed to have arrived
  -- via the action route''s URL before any admin_action is processed --
  -- otherwise the public route (which has no auth_fn at all, by design, so
  -- the blog itself stays anonymously readable) would let anyone reach this
  -- same code with no authentication challenge ever having been issued.
  {
    declare admin_action any;
    admin_action := http_param (''admin_action'');
    if (isstring (admin_action) and trim (admin_action) <> '''')
    {
      declare admin_result varchar;
      declare req_lines any;
      declare on_action_route int;
      admin_action := trim (admin_action);

      on_action_route := 0;
      {
        declare exit handler for sqlstate ''*'' { ; };
        req_lines := http_request_header ();
        if (length (req_lines) > 0 and strstr (cast (aref (req_lines, 0) as varchar), ''{{ACTION_ROUTE}}'') is not null)
          on_action_route := 1;
      }

      if (on_action_route = 0)
      {
        http_header (''Status: 403 Forbidden\r\nContent-Type: text/plain; charset=UTF-8\r\n'');
        http (''Forbidden: admin actions must be submitted via the action route, which requires signing in.'');
        return;
      }

      -- A VAL-authenticated action (cookie or client certificate, both sent
      -- by the browser automatically) must carry the dashboard''s form
      -- token; DB.DBA.WEBLOG_ADMIN_AUTH_FN set the expected value. 400,
      -- not 403: the route''s 403 page is VAL''s login page, which would
      -- just send an already signed-in admin back again.
      {
        declare need_tok, got_tok any;
        need_tok := connection_get (''weblog_admin_csrf'');
        got_tok := http_param (''admin_token'');
        if (isstring (need_tok) and need_tok <> '''' and (not isstring (got_tok) or got_tok <> need_tok))
        {
          http_request_status (''HTTP/1.1 400 Bad Request'');
          http_header (''Content-Type: text/plain; charset=UTF-8\r\n'');
          http (''Rejected: this admin action did not come from the dashboard (missing or out-of-date form token). Reload the dashboard and try again.'');
          return;
        }
      }

      admin_result := ''Unknown admin action.'';
      {
        declare exit handler for sqlstate ''*''
        {
          admin_result := ''Something went wrong processing that action. Please try again in a moment.'';
        };
        if (admin_action = ''send_digest_now'')
        {
          if ((select count (*) from DB.DBA.SYS_PROCEDURES where P_NAME = ''DB.DBA.WEBLOG_NEWSLETTER_SEND_DIGEST'') > 0)
            admin_result := DB.DBA.WEBLOG_NEWSLETTER_SEND_DIGEST (''{{DAV_COLLECTION}}'');
          else
            admin_result := ''The newsletter feature is not installed yet.'';
        }
        else if (admin_action = ''set_digest_interval'')
        {
          declare minutes_param any;
          declare minutes_val int;
          minutes_param := http_param (''minutes'');
          minutes_val := 0;
          if (isstring (minutes_param)) minutes_val := atoi (trim (minutes_param));
          if (minutes_val < 1)
          {
            admin_result := ''Please provide a positive number of minutes.'';
          }
          else if ((select count (*) from DB.DBA.SYS_PROCEDURES where P_NAME = ''DB.DBA.WEBLOG_NEWSLETTER_SCHEDULE_DIGEST'') > 0)
          {
            admin_result := DB.DBA.WEBLOG_NEWSLETTER_SCHEDULE_DIGEST (sprintf (''weblog-newsletter-digest:%s'', ''{{DAV_COLLECTION}}''), ''{{DAV_COLLECTION}}'', minutes_val);
          }
          else
          {
            admin_result := ''The newsletter feature is not installed yet.'';
          }
        }
        else if (admin_action = ''set_digest_mode'')
        {
          declare mode_param varchar;
          declare deploy_pwd2 any;
          mode_param := http_param (''mode'');
          if (not isstring (mode_param)) mode_param := '''';
          mode_param := lower (trim (mode_param));
          if (mode_param <> ''digest'' and mode_param <> ''immediate'')
          {
            admin_result := ''Mode must be either "digest" or "immediate".'';
          }
          else
          {
            -- DAV_PROP_SET_INT, not DAV_PROP_SET as USER (whichever account
            -- this VSP executes as, the route''s vsp_user) -- the latter
            -- needs USER''s SQL password hash via pwd_magic_calc and
            -- silently writes nothing when that account''s SQL login is
            -- disabled or the hash otherwise fails to resolve (confirmed
            -- live on a real instance where vsp_user was SQL-disabled: every
            -- admin_action save appeared to succeed but changed nothing).
            deploy_pwd2 := DB.DBA.DAV_PROP_SET_INT (''{{DAV_COLLECTION}}'', ''weblog:newsletterMode'', mode_param, null, null, 0, 0, 1);
            if (not isinteger (deploy_pwd2) or deploy_pwd2 < 0)
              admin_result := sprintf (''Could not save the newsletter mode (DAV error %s).'', cast (deploy_pwd2 as varchar));
            else
              admin_result := sprintf (''Newsletter mode set to "%s".'', mode_param);
          }
        }
        else if (admin_action = ''set_content_mode'')
        {
          declare content_mode_param varchar;
          declare deploy_pwd3 any;
          content_mode_param := http_param (''content_mode'');
          if (not isstring (content_mode_param)) content_mode_param := '''';
          content_mode_param := lower (trim (content_mode_param));
          if (content_mode_param <> ''auto'' and content_mode_param <> ''snippet'' and content_mode_param <> ''full'')
          {
            admin_result := ''Content mode must be "auto", "snippet", or "full".'';
          }
          else
          {
            deploy_pwd3 := DB.DBA.DAV_PROP_SET_INT (''{{DAV_COLLECTION}}'', ''weblog:newsletterContentMode'', content_mode_param, null, null, 0, 0, 1);
            if (not isinteger (deploy_pwd3) or deploy_pwd3 < 0)
              admin_result := sprintf (''Could not save the email content mode (DAV error %s).'', cast (deploy_pwd3 as varchar));
            else
              admin_result := sprintf (''Email content mode set to "%s".'', content_mode_param);
          }
        }
        else if (admin_action = ''set_skin'')
        {
          declare skin_param varchar;
          declare deploy_pwd4 any;
          skin_param := http_param (''skin_choice'');
          if (not isstring (skin_param)) skin_param := '''';
          skin_param := lower (trim (skin_param));
          if (skin_param <> ''classic'' and skin_param <> ''editorial'')
          {
            admin_result := ''Skin must be either "classic" or "editorial".'';
          }
          else
          {
            deploy_pwd4 := DB.DBA.DAV_PROP_SET_INT (''{{DAV_COLLECTION}}'', ''weblog:skin'', skin_param, null, null, 0, 0, 1);
            if (not isinteger (deploy_pwd4) or deploy_pwd4 < 0)
              admin_result := sprintf (''Could not save the skin (DAV error %s).'', cast (deploy_pwd4 as varchar));
            else
              admin_result := sprintf (''Skin set to "%s".'', skin_param);
          }
        }
        else if (admin_action = ''set_email_template'')
        {
          -- Each outbound email type maps to one subject property and (for
          -- types whose body is admin-editable free text, not generated
          -- content like the digest''s post cards) one body property.
          -- required lists the {{TOKEN}}s that MUST survive in the saved
          -- body -- e.g. a confirm email with no {{CONFIRM_URL}} would have
          -- no way to actually confirm, so that save is rejected outright
          -- rather than silently shipping a broken email later.
          declare et_type, et_subject, et_body, et_reset varchar;
          declare et_subject_prop, et_body_prop, et_check, et_fail varchar;
          declare et_required any;
          declare et_rc any;
          et_type := http_param (''template_type'');
          et_subject := http_param (''subject'');
          et_body := http_param (''body'');
          et_reset := http_param (''reset'');
          if (not isstring (et_type)) et_type := '''';
          if (not isstring (et_subject)) et_subject := '''';
          if (not isstring (et_body)) et_body := '''';
          if (not isstring (et_reset)) et_reset := '''';
          et_type := trim (et_type);
          et_subject := trim (et_subject);

          et_subject_prop := null;
          et_body_prop := null;
          et_required := vector ();
          if (et_type = ''confirm'')
          {
            et_subject_prop := ''weblog:emailSubjectConfirm''; et_body_prop := ''weblog:emailBodyConfirm'';
            et_required := vector (''{{CONFIRM_URL}}'');
          }
          else if (et_type = ''digest'')
          {
            et_subject_prop := ''weblog:emailSubjectDigest''; et_body_prop := ''weblog:emailIntroDigest'';
          }
          else if (et_type = ''immediate'')
          {
            et_subject_prop := ''weblog:emailSubjectImmediate'';
          }
          else if (et_type = ''activation'')
          {
            et_subject_prop := ''weblog:emailSubjectActivation''; et_body_prop := ''weblog:emailBodyActivation'';
            -- No required placeholder: the unsubscribe link is always added
            -- (HTML footer, List-Unsubscribe header, plain-text part).
          }
          else if (et_type = ''unsubscribe_notice'')
          {
            et_subject_prop := ''weblog:emailSubjectUnsubscribeNotice''; et_body_prop := ''weblog:emailBodyUnsubscribeNotice'';
            et_required := vector (''{{RESUBSCRIBE_URL}}'');
          }
          else if (et_type = ''admin_alert'')
          {
            et_subject_prop := ''weblog:emailSubjectAdminAlert'';
          }

          if (et_subject_prop is null)
          {
            admin_result := ''Unknown email template type.'';
          }
          else if (et_reset = ''1'')
          {
            declare exit handler for sqlstate ''*'' { ; };
            DB.DBA.DAV_PROP_REMOVE_INT (''{{DAV_COLLECTION}}'', et_subject_prop, null, null, 0, 0);
            if (et_body_prop is not null)
              DB.DBA.DAV_PROP_REMOVE_INT (''{{DAV_COLLECTION}}'', et_body_prop, null, null, 0, 0);
            admin_result := ''Email template reset to the default.'';
          }
          else if (et_subject = '''')
          {
            admin_result := ''Subject is required.'';
          }
          else
          {
            et_check := '''';
            if (et_body_prop is not null and length (et_required) > 0)
              et_check := DB.DBA.WEBLOG_CHECK_EMAIL_TEMPLATE_TOKENS (et_body, et_required);
            if (et_check <> '''')
            {
              admin_result := sprintf (''Could not save: %s.'', et_check);
            }
            else
            {
              et_fail := '''';
              et_rc := DB.DBA.DAV_PROP_SET_INT (''{{DAV_COLLECTION}}'', et_subject_prop, et_subject, null, null, 0, 0, 1);
              if (not isinteger (et_rc) or et_rc < 0) et_fail := ''subject'';
              if (et_body_prop is not null)
              {
                et_rc := DB.DBA.DAV_PROP_SET_INT (''{{DAV_COLLECTION}}'', et_body_prop, et_body, null, null, 0, 0, 1);
                if (not isinteger (et_rc) or et_rc < 0) et_fail := et_fail || '' body'';
              }
              if (et_fail <> '''')
                admin_result := sprintf (''Could not save the %s.'', trim (et_fail));
              else
                admin_result := ''Email template saved.'';
            }
          }
        }
        else if (admin_action = ''set_email_config'')
        {
          declare fn_param, fa_param, smtp_param, base_param, admin_email_param, admin_name_param, logo_param varchar;
          declare deploy_pwd5 any;
          fn_param := http_param (''from_name'');
          fa_param := http_param (''from_address'');
          smtp_param := http_param (''smtp_server'');
          base_param := http_param (''confirm_base_url'');
          admin_email_param := http_param (''admin_email'');
          admin_name_param := http_param (''admin_name'');
          if (not isstring (admin_name_param)) admin_name_param := '''';
          admin_name_param := trim (admin_name_param);
          logo_param := http_param (''logo_url'');
          if (not isstring (logo_param)) logo_param := '''';
          logo_param := trim (logo_param);
          if (not isstring (fn_param)) fn_param := '''';
          if (not isstring (fa_param)) fa_param := '''';
          if (not isstring (smtp_param)) smtp_param := '''';
          if (not isstring (base_param)) base_param := '''';
          if (not isstring (admin_email_param)) admin_email_param := '''';
          fn_param := trim (fn_param);
          fa_param := trim (fa_param);
          smtp_param := trim (smtp_param);
          base_param := trim (base_param);
          admin_email_param := trim (admin_email_param);
          if (fn_param = '''' or fa_param = '''')
          {
            admin_result := ''From name and from address are required.'';
          }
          else if (logo_param <> '''' and lower (logo_param) <> ''none'' and logo_param not like ''http://%'' and logo_param not like ''https://%'')
          {
            admin_result := ''Logo image URL must be an http(s) URL -- or blank for the OpenLink logo, or none for no logo.'';
          }
          else if (admin_email_param <> '''' and (strchr (admin_email_param, ''@'') is null or strchr (admin_email_param, ''.'') is null))
          {
            admin_result := ''Admin email looks invalid -- leave it blank to clear it, or provide a valid address.'';
          }
          else
          {
            declare email_props any;
            declare email_pi int;
            declare email_fail varchar;
            email_fail := '''';
            email_props := vector (''weblog:newsletterFromName'', fn_param,
                                   ''weblog:newsletterFromAddress'', fa_param,
                                   ''weblog:newsletterSmtpServer'', smtp_param,
                                   ''weblog:newsletterConfirmBaseUrl'', base_param,
                                   ''weblog:adminEmail'', admin_email_param,
                                   ''weblog:adminName'', admin_name_param,
                                   ''weblog:emailLogoUrl'', logo_param);
            for (email_pi := 0; email_pi < length (email_props); email_pi := email_pi + 2)
            {
              deploy_pwd5 := DB.DBA.DAV_PROP_SET_INT (''{{DAV_COLLECTION}}'', email_props[email_pi], email_props[email_pi + 1], null, null, 0, 0, 1);
              if (not isinteger (deploy_pwd5) or deploy_pwd5 < 0)
                email_fail := email_fail || sprintf (''%s (DAV error %s); '', email_props[email_pi], cast (deploy_pwd5 as varchar));
            }
            if (email_fail <> '''')
              admin_result := sprintf (''Could not save: %s'', email_fail);
            else
              admin_result := ''Email server configuration saved.'';
          }
        }
        else if (admin_action = ''set_digest_schedule'')
        {
          declare digest_enabled_param, minutes_param2 varchar;
          declare minutes_val2 int;
          digest_enabled_param := http_param (''digest_enabled'');
          minutes_param2 := http_param (''minutes'');
          if (not isstring (digest_enabled_param)) digest_enabled_param := ''1'';
          minutes_val2 := 0;
          if (isstring (minutes_param2)) minutes_val2 := atoi (trim (minutes_param2));
          if (digest_enabled_param = ''0'')
          {
            if ((select count (*) from DB.DBA.SYS_PROCEDURES where P_NAME = ''DB.DBA.WEBLOG_NEWSLETTER_UNSCHEDULE_DIGEST'') > 0)
            {
              DB.DBA.WEBLOG_NEWSLETTER_UNSCHEDULE_DIGEST (sprintf (''weblog-newsletter-digest:%s'', ''{{DAV_COLLECTION}}''));
              admin_result := ''Newsletter digest schedule turned off.'';
            }
            else
              admin_result := ''The newsletter feature is not installed yet.'';
          }
          else if (minutes_val2 < 1)
          {
            admin_result := ''Please provide a positive number of minutes.'';
          }
          else if ((select count (*) from DB.DBA.SYS_PROCEDURES where P_NAME = ''DB.DBA.WEBLOG_NEWSLETTER_SCHEDULE_DIGEST'') > 0)
          {
            DB.DBA.WEBLOG_NEWSLETTER_SCHEDULE_DIGEST (sprintf (''weblog-newsletter-digest:%s'', ''{{DAV_COLLECTION}}''), ''{{DAV_COLLECTION}}'', minutes_val2);
            admin_result := sprintf (''Newsletter digest schedule set to every %d minutes.'', minutes_val2);
          }
          else
          {
            admin_result := ''The newsletter feature is not installed yet.'';
          }
        }
        else if (admin_action = ''set_dashboard_schedule'')
        {
          declare dash_enabled_param, dash_minutes_param varchar;
          declare dash_minutes_val int;
          dash_enabled_param := http_param (''dash_enabled'');
          dash_minutes_param := http_param (''dash_minutes'');
          if (not isstring (dash_enabled_param)) dash_enabled_param := ''1'';
          dash_minutes_val := 0;
          if (isstring (dash_minutes_param)) dash_minutes_val := atoi (trim (dash_minutes_param));
          if (dash_enabled_param = ''0'')
          {
            if ((select count (*) from DB.DBA.SYS_PROCEDURES where P_NAME = ''DB.DBA.WEBLOG_DASHBOARD_UNSCHEDULE_REFRESH'') > 0)
            {
              DB.DBA.WEBLOG_DASHBOARD_UNSCHEDULE_REFRESH (sprintf (''weblog-dashboard-refresh:%s'', ''{{DAV_COLLECTION}}''));
              admin_result := ''Dashboard auto-refresh turned off.'';
            }
            else
              admin_result := ''The newsletter feature is not installed yet.'';
          }
          else if (dash_minutes_val < 1)
          {
            admin_result := ''Please provide a positive number of minutes.'';
          }
          else if ((select count (*) from DB.DBA.SYS_PROCEDURES where P_NAME = ''DB.DBA.WEBLOG_DASHBOARD_SCHEDULE_REFRESH'') > 0)
          {
            DB.DBA.WEBLOG_DASHBOARD_SCHEDULE_REFRESH (sprintf (''weblog-dashboard-refresh:%s'', ''{{DAV_COLLECTION}}''), ''{{DAV_COLLECTION}}'', dash_minutes_val);
            admin_result := sprintf (''Dashboard auto-refresh set to every %d minutes.'', dash_minutes_val);
          }
          else
          {
            admin_result := ''The newsletter feature is not installed yet.'';
          }
        }
        else if (admin_action = ''set_post_category'')
        {
          -- Dedicated, single-purpose: touches ONLY schema:category, never
          -- schema:position. A blank submission clears the tag -- this form
          -- has no other field competing for "blank means what?", unlike
          -- the earlier combined tag+pin form it replaces.
          declare post_name_param, category_param varchar;
          declare deploy_pwd6 any;
          post_name_param := http_param (''post_name'');
          category_param := http_param (''category'');
          if (not isstring (post_name_param)) post_name_param := '''';
          if (not isstring (category_param)) category_param := '''';
          post_name_param := trim (post_name_param);
          category_param := trim (category_param);
          if (post_name_param = '''')
          {
            admin_result := ''Please choose a post.'';
          }
          else if (post_name_param like ''._%'')
          {
            admin_result := ''Refusing to tag a macOS sidecar resource.'';
          }
          else
          {
            declare post_target varchar;
            post_target := ''{{DAV_COLLECTION}}'' || post_name_param;
            deploy_pwd6 := DB.DBA.DAV_PROP_SET_INT (post_target, ''schema:category'', category_param, null, null, 0, 0, 1);
            if (not isinteger (deploy_pwd6) or deploy_pwd6 < 0)
              admin_result := sprintf (''Could not update the category for "%s" (DAV error %s).'', post_name_param, cast (deploy_pwd6 as varchar));
            else
              admin_result := case when category_param = '''' then sprintf (''Category cleared for "%s".'', post_name_param) else sprintf (''"%s" tagged "%s".'', post_name_param, category_param) end;
          }
        }
        else if (admin_action = ''set_post_pin'')
        {
          -- Dedicated, single-purpose: touches ONLY schema:position, never
          -- schema:category -- a one-click Pin/Unpin button next to a post
          -- can never accidentally wipe that post''s tag as a side effect.
          declare pin_post_param, pin_value_param varchar;
          pin_post_param := http_param (''post_name'');
          pin_value_param := http_param (''pinned'');
          if (not isstring (pin_post_param)) pin_post_param := '''';
          if (not isstring (pin_value_param)) pin_value_param := ''1'';
          pin_post_param := trim (pin_post_param);
          pin_value_param := trim (pin_value_param);
          if (pin_post_param = '''')
          {
            admin_result := ''Please choose a post.'';
          }
          else if (pin_post_param like ''._%'')
          {
            admin_result := ''Refusing to pin a macOS sidecar resource.'';
          }
          else if ((select count (*) from DB.DBA.SYS_PROCEDURES where P_NAME = ''DB.DBA.WEBLOG_DAV_SET_PIN'') > 0)
          {
            DB.DBA.WEBLOG_DAV_SET_PIN (''{{DAV_COLLECTION}}'', pin_post_param, atoi (pin_value_param), USER);
            admin_result := sprintf (''"%s" %s.'', pin_post_param, case when pin_value_param = ''1'' then ''pinned'' else ''unpinned'' end);
          }
          else
          {
            admin_result := ''Pinning needs templates/register-weblog-pinning-tool.sql installed.'';
          }
        }
        else if (admin_action = ''admin_unsubscribe'')
        {
          -- Runs the exact same code path a subscriber''s own unsubscribe
          -- link runs (RDF-mirror retraction included) -- an admin-
          -- triggered manual unsubscribe, not a separate mechanism to keep
          -- in sync with that one.
          declare sub_token_param varchar;
          sub_token_param := http_param (''sub_token'');
          if (not isstring (sub_token_param)) sub_token_param := '''';
          sub_token_param := trim (sub_token_param);
          if (sub_token_param = '''')
          {
            admin_result := ''Missing subscriber token.'';
          }
          else if ((select count (*) from DB.DBA.SYS_PROCEDURES where P_NAME = ''DB.DBA.WEBLOG_NEWSLETTER_UNSUBSCRIBE'') > 0)
          {
            -- notify=1: the subscriber has no on-screen confirmation of
            -- this (the admin is the one looking at the dashboard), so
            -- send them a final email confirming they''ve been removed.
            admin_result := DB.DBA.WEBLOG_NEWSLETTER_UNSUBSCRIBE (sub_token_param, 1);
          }
          else
          {
            admin_result := ''The newsletter feature is not installed yet.'';
          }
        }
        else if (admin_action = ''import_subscribers_csv'')
        {
          declare import_file any;
          declare welcome_subject_p, welcome_body_p varchar;
          welcome_subject_p := http_param (''welcome_subject'');
          welcome_body_p := http_param (''welcome_body'');
          if (not isstring (welcome_subject_p)) welcome_subject_p := '''';
          if (not isstring (welcome_body_p)) welcome_body_p := '''';
          import_file := http_param (''importfile'');
          if (import_file is null)
            admin_result := ''Please choose a CSV file to upload.'';
          else if (not isstring (import_file))
            admin_result := sprintf (''Unexpected upload type (not a string): %s'', case when isarray (import_file) then ''ARRAY'' else ''OTHER'' end);
          else if (trim (import_file) = '''')
            admin_result := ''The uploaded CSV file appears to be empty.'';
          else if ((select count (*) from DB.DBA.SYS_PROCEDURES where P_NAME = ''DB.DBA.WEBLOG_NEWSLETTER_IMPORT_CSV'') > 0)
            admin_result := DB.DBA.WEBLOG_NEWSLETTER_IMPORT_CSV (''{{DAV_COLLECTION}}'', import_file, welcome_subject_p, welcome_body_p);
          else
            admin_result := ''The newsletter feature is not installed yet.'';
        }
        else if (admin_action = ''import_subscribers_rdf'')
        {
          declare import_file any;
          declare welcome_subject_p, welcome_body_p varchar;
          welcome_subject_p := http_param (''welcome_subject'');
          welcome_body_p := http_param (''welcome_body'');
          if (not isstring (welcome_subject_p)) welcome_subject_p := '''';
          if (not isstring (welcome_body_p)) welcome_body_p := '''';
          declare rdf_format_param varchar;
          import_file := http_param (''importfile'');
          rdf_format_param := http_param (''rdf_format'');
          if (not isstring (rdf_format_param)) rdf_format_param := ''turtle'';
          if (import_file is null)
            admin_result := ''Please choose an RDF file to upload.'';
          else if (not isstring (import_file))
            admin_result := sprintf (''Unexpected upload type (not a string): %s'', case when isarray (import_file) then ''ARRAY'' else ''OTHER'' end);
          else if (trim (import_file) = '''')
            admin_result := ''The uploaded RDF file appears to be empty.'';
          else if ((select count (*) from DB.DBA.SYS_PROCEDURES where P_NAME = ''DB.DBA.WEBLOG_NEWSLETTER_IMPORT_RDF'') > 0)
            admin_result := DB.DBA.WEBLOG_NEWSLETTER_IMPORT_RDF (''{{DAV_COLLECTION}}'', import_file, rdf_format_param, welcome_subject_p, welcome_body_p);
          else
            admin_result := ''The newsletter feature is not installed yet.'';
        }
        else if (admin_action = ''import_subscribers_manual'')
        {
          declare mi, total_rows, imported INTEGER;
          declare has_procs INTEGER;
          declare fail_list varchar;
          declare welcome_subject_p, welcome_body_p varchar;
          welcome_subject_p := http_param (''welcome_subject'');
          welcome_body_p := http_param (''welcome_body'');
          if (not isstring (welcome_subject_p)) welcome_subject_p := '''';
          if (not isstring (welcome_body_p)) welcome_body_p := '''';
          has_procs := (select count (*) from DB.DBA.SYS_PROCEDURES where P_NAME = ''DB.DBA.WEBLOG_NEWSLETTER_IMPORT_ONE'');
          total_rows := 0;
          imported := 0;
          fail_list := '''';
          if (has_procs > 0)
          {
            for (mi := 1; mi <= 5; mi := mi + 1)
            {
              declare nm, em varchar;
              nm := http_param (sprintf (''name%d'', mi));
              em := http_param (sprintf (''email%d'', mi));
              if (not isstring (nm)) nm := '''';
              if (not isstring (em)) em := '''';
              -- Lowercased, not just trimmed -- WEBLOG_SUBSCRIBER_UQ''s
              -- unique index compares the literal string, so this keeps
              -- "John@x.com" and "john@x.com" from being treated as
              -- different addresses; every other write path (subscribe,
              -- CSV/RDF import) canonicalizes the same way.
              em := lower (trim (em));
              if (em <> '''')
              {
                total_rows := total_rows + 1;
                if (strchr (em, ''@'') is null or strchr (em, ''.'') is null)
                  fail_list := fail_list || sprintf (''%s (invalid address); '', em);
                else
                {
                  declare dup_status varchar;
                  dup_status := null;
                  for (select WS_STATUS as _s from DB.DBA.WEBLOG_SUBSCRIBER
                        where WS_DAV_COLLECTION = ''{{DAV_COLLECTION}}'' and WS_EMAIL = em) do
                    dup_status := _s;
                  if (dup_status = ''confirmed'')
                    fail_list := fail_list || sprintf (''%s (already a confirmed subscriber); '', em);
                  else if (DB.DBA.WEBLOG_NEWSLETTER_IMPORT_ONE (''{{DAV_COLLECTION}}'', em, null, trim (nm), welcome_subject_p, welcome_body_p) = 1)
                    imported := imported + 1;
                  else
                    fail_list := fail_list || sprintf (''%s (could not be added); '', em);
                }
              }
            }
          }
          if (has_procs = 0)
            admin_result := ''The newsletter feature is not installed yet.'';
          else if (total_rows = 0)
            admin_result := ''Please fill in at least one email address.'';
          else if (fail_list <> '''' and imported = 0)
            admin_result := sprintf (''Manual entry failed for: %s'', fail_list);
          else if (fail_list <> '''')
            admin_result := sprintf (''Manual entry: %d row(s) processed, %d added. Failed for: %s'', total_rows, imported, fail_list);
          else
            admin_result := sprintf (''Manual entry: %d row(s) processed, %d added.'', total_rows, imported);
        }
      }

      -- Regenerate the dashboard snapshot BEFORE sending the admin back to
      -- it, so the page they land on already reflects this action (the
      -- earlier stale-cache confusion this session -- "still shows
      -- pending" right after confirming -- was exactly this gap). Then
      -- return to the dashboard itself with the result in the query
      -- string, instead of a separate "here''s what happened, click Back"
      -- page: a custom Status: header does not reliably change the actual
      -- wire-level response code on this VHOST route (confirmed live
      -- 2026-09-23 -- a 403 case still came back as a literal 200 OK), so
      -- a real Location-header redirect can''t be relied on either; a
      -- meta-refresh plus an immediate JS location.replace() both act at
      -- the HTML/DOM level and don''t depend on that, so either one alone
      -- is enough, and together they''re a reliable fallback pair. The
      -- dashboard''s own page-load script (WEBLOG_DASHBOARD_REFRESH) reads
      -- admin_msg from the query string and shows it as a dismissible
      -- banner, then strips it from the URL.
      {
        declare exit handler for sqlstate ''*'' { ; };
        if ((select count (*) from DB.DBA.SYS_PROCEDURES where P_NAME = ''DB.DBA.WEBLOG_DASHBOARD_REFRESH'') > 0)
          DB.DBA.WEBLOG_DASHBOARD_REFRESH (''{{DAV_COLLECTION}}'');
      }
      -- Encode the message exactly once via the same %U conversion already
      -- trusted everywhere else in this file for building links, then
      -- reuse that one value verbatim in all three destinations below --
      -- it contains only URL-safe characters, so embedding it inside a JS
      -- string literal needs no separate JS-escaping step (and doing that
      -- escaping ad hoc, e.g. with encodeURIComponent() around the RAW
      -- unencoded message, would have been unsafe: an admin_result
      -- containing a literal double-quote -- plausible, filenames and
      -- category text both flow into it -- breaks out of the JS string).
      {
        declare admin_msg_enc varchar;
        admin_msg_enc := sprintf (''%U'', admin_result);
        http_header (''Content-Type: text/html; charset=UTF-8\r\n'');
        http (sprintf (''<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"/><meta http-equiv="refresh" content="0;url={{ADMIN_ROUTE}}?admin_msg=%s"/><title>Admin Action</title></head><body><script>location.replace("{{ADMIN_ROUTE}}?admin_msg=%s");</script><noscript><a href="{{ADMIN_ROUTE}}?admin_msg=%s">Continue to the dashboard</a></noscript></body></html>'',
          admin_msg_enc, admin_msg_enc, admin_msg_enc));
      }
      return;
    }
  }

  -- Newsletter subscribe/confirm/unsubscribe dispatch. This has to live in
  -- index.vsp itself (a dedicated newsletter.vsp file does NOT work: the
  -- VSP-only VHOST route redirects any nested path -- including a POST to
  -- newsletter.vsp -- by appending a trailing slash, which turns the POST
  -- into a GET and loses the form body; the query-param approach below
  -- avoids that entirely). Works whether or not register-weblog-newsletter.sql
  -- has been installed yet -- it reports a clear message instead of a raw
  -- VSP fault if the newsletter procedures are missing.
  {
    declare nl_action, nl_email, nl_country, nl_token, nl_result, nl_site_base varchar;
    declare nl_has_procs, nl_is_post, nl_needs_confirm_post int;
    declare nl_confirm_label varchar;
    nl_action := http_param (''nl_action'');
    if (not isstring (nl_action)) nl_action := '''';
    nl_action := lower (trim (nl_action));
    if (nl_action <> '''')
    {
      -- RFC 8058 / basic CSRF hygiene: ''confirm'' and ''unsubscribe'' change
      -- state from a link an unauthenticated party controls (it''s in an
      -- email). Mail-security gateways routinely PREFETCH every link in a
      -- message with a plain GET to scan for phishing -- if a GET here
      -- executed the action, that prefetch silently confirms/unsubscribes
      -- the real subscriber before they ever open the email (confirmed live
      -- 2026-09-23: a List-Unsubscribe header addition caused exactly this).
      -- A GET must only ever render a confirmation page with a same-URL POST
      -- form; only an actual POST (a human''s click-through, or a mail
      -- client''s List-Unsubscribe-Post one-click) performs the change.
      nl_is_post := 0;
      {
        declare exit handler for sqlstate ''*'' { ; };
        declare req_lines any;
        req_lines := http_request_header ();
        if (length (req_lines) > 0 and cast (aref (req_lines, 0) as varchar) like ''POST %'')
          nl_is_post := 1;
      }
      nl_email := http_param (''email'');
      nl_country := http_param (''country'');
      nl_token := http_param (''token'');
      nl_result := ''Unknown or missing action.'';
      nl_needs_confirm_post := 0;
      nl_confirm_label := '''';
      nl_has_procs := 0;
      {
        declare exit handler for sqlstate ''*'' { nl_has_procs := 0; };
        if ((select count (*) from DB.DBA.SYS_PROCEDURES where P_NAME = ''DB.DBA.WEBLOG_NEWSLETTER_SUBSCRIBE'') > 0)
          nl_has_procs := 1;
      }
      if (nl_has_procs = 0)
      {
        nl_result := ''The newsletter feature is not installed on this server yet -- ask the site operator to run templates/register-weblog-newsletter.sql.'';
      }
      else if ((nl_action = ''confirm'' or nl_action = ''unsubscribe'') and nl_is_post = 0 and isstring (nl_token) and trim (nl_token) <> '''')
      {
        nl_needs_confirm_post := 1;
        nl_confirm_label := case when nl_action = ''confirm'' then ''confirm your subscription'' else ''unsubscribe from this newsletter'' end;
      }
      else
      {
        -- Defense in depth for a public, unauthenticated form endpoint: an
        -- unexpected failure in any of these procedures must still render
        -- the friendly result page below, never a raw SQL error page.
        declare exit handler for sqlstate ''*''
        {
          nl_result := ''Something went wrong processing that request. Please try again in a moment.'';
        };
        if (nl_action = ''subscribe'')
        {
          declare nl_trap any;
          nl_site_base := site_base;
          nl_trap := http_param (''website'');
          -- Subscribing sends an email to an address anyone can type, so it
          -- is a POST from the form only: a plain link, an image tag or a
          -- crawler following links must never trigger it. The "website"
          -- field is invisible to people; a bot that fills it is answered
          -- as if it had succeeded and nothing is stored or sent.
          if (newsletter_enabled <> ''true'')
            nl_result := ''This weblog is not accepting subscriptions.'';
          else if (nl_is_post = 0)
            nl_result := ''Please use the subscribe form on this page.'';
          else if (isstring (nl_trap) and trim (nl_trap) <> '''')
            nl_result := ''Almost there -- check your inbox and click the confirmation link.'';
          else if (isstring (nl_email) and trim (nl_email) <> '''')
            nl_result := DB.DBA.WEBLOG_NEWSLETTER_SUBSCRIBE (''{{DAV_COLLECTION}}'', trim (nl_email), nl_country, nl_site_base);
          else
            nl_result := ''Please provide a valid email address.'';
        }
        else if (nl_action = ''confirm'' and isstring (nl_token) and trim (nl_token) <> '''')
        {
          nl_result := DB.DBA.WEBLOG_NEWSLETTER_CONFIRM (trim (nl_token));
        }
        else if (nl_action = ''unsubscribe'' and isstring (nl_token) and trim (nl_token) <> '''')
        {
          nl_result := DB.DBA.WEBLOG_NEWSLETTER_UNSUBSCRIBE (trim (nl_token));
        }
      }
      http_header (''Content-Type: text/html; charset=UTF-8\r\n'');
      if (nl_needs_confirm_post = 1)
      {
        http (sprintf (''<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"/><meta name="viewport" content="width=device-width, initial-scale=1"/><title>%V Newsletter</title><style>body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Helvetica,Arial,sans-serif;background:#f5f8fb;color:#172838;}main{max-width:30rem;margin:2rem;padding:2rem 2.25rem;border:1px solid #d5e3ec;border-radius:8px;background:#fff;box-shadow:0 14px 34px rgba(7,19,29,0.10);text-align:center;}h1{font-size:1.3rem;margin:0 0 1rem;}p{line-height:1.55;}button{font:inherit;font-size:.92rem;font-weight:600;padding:.6rem 1.3rem;border-radius:6px;border:1px solid #1599d3;cursor:pointer;background:#1599d3;color:#fff;}a{color:#1599d3;}</style></head><body><main><h1>%V Newsletter</h1><p>Click below to %V.</p><form method="post" action="{{PUBLIC_ROUTE}}"><input type="hidden" name="nl_action" value="%V"/><input type="hidden" name="token" value="%V"/><button type="submit">Confirm</button></form><p><a href="{{PUBLIC_ROUTE}}">&larr; Back to the weblog</a></p></main></body></html>'',
          ''{{WEBLOG_TITLE}}'', ''{{WEBLOG_TITLE}}'', nl_confirm_label, nl_action, trim (nl_token)));
      }
      else
      {
        http (sprintf (''<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"/><meta name="viewport" content="width=device-width, initial-scale=1"/><title>%V Newsletter</title><style>body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Helvetica,Arial,sans-serif;background:#f5f8fb;color:#172838;}main{max-width:30rem;margin:2rem;padding:2rem 2.25rem;border:1px solid #d5e3ec;border-radius:8px;background:#fff;box-shadow:0 14px 34px rgba(7,19,29,0.10);text-align:center;}h1{font-size:1.3rem;margin:0 0 1rem;}p{line-height:1.55;}a{color:#1599d3;}</style></head><body><main><h1>%V Newsletter</h1><p>%V</p><p><a href="{{PUBLIC_ROUTE}}">&larr; Back to the weblog</a></p></main></body></html>'', ''{{WEBLOG_TITLE}}'', ''{{WEBLOG_TITLE}}'', nl_result));
      }
      return;
    }
  }

  -- Built-page cache for plain page views (not searches, feeds or form
  -- posts): answered from DB.DBA.WEBLOG_PAGE_CACHE while nothing the page
  -- shows has changed, and with 304 Not Modified when the browser already
  -- holds the current copy (ETag). See WEBLOG_PAGE_FINGERPRINT.
  declare page_cache_store int;
  declare page_cache_key, page_fp, page_etag, page_inm, page_cached any;
  page_cache_store := 0;
  page_fp := null;
  if (q = '''' and feed_type = '''' and http_request_get (''REQUEST_METHOD'') = ''GET'')
  {
    -- If the cache step fails for any reason, build the page as usual.
    {
      declare exit handler for sqlstate ''*'' { page_fp := null; };
      page_fp := DB.DBA.WEBLOG_PAGE_FINGERPRINT (''{{DAV_COLLECTION}}'');
    }
  }
  if (page_fp is not null)
  {
    page_cache_key := concat (site_base, ''|'', coalesce (http_request_get (''QUERY_STRING''), ''''));
    page_etag := concat (''"'', md5 (concat (page_fp, ''|'', page_cache_key)), ''"'');
    page_inm := http_request_header (http_request_header (), ''If-None-Match'', null, null);
    if (isstring (page_inm) and page_inm = page_etag)
    {
      http_request_status (''HTTP/1.1 304 Not Modified'');
      http_header (concat (''ETag: '', page_etag, ''\r\nCache-Control: no-cache\r\n''));
      return;
    }
    http_header (concat (''Content-Type: text/html; charset=UTF-8\r\nETag: '', page_etag, ''\r\nCache-Control: no-cache\r\n''));
    page_cached := null;
    {
      declare exit handler for sqlstate ''*'' { page_cached := null; };
      page_cached := DB.DBA.WEBLOG_PAGE_CACHE_GET (''{{DAV_COLLECTION}}'', page_cache_key, page_fp);
    }
    if (page_cached is not null)
    {
      http (page_cached);
      return;
    }
    page_cache_store := 1;
  }

  -- Pass 1: collect .html and .md resources; note stems that have an HTML rendition
  all_rows := vector ();
  html_stems := dict_new (61);
  if (q = '''')
  {
    for (select RES_ID as _id, RES_NAME as _name, RES_MOD_TIME as _mod
           from WS.WS.SYS_DAV_RES
          where (RES_FULL_PATH like ''{{DAV_COLLECTION}}%.html''
              or RES_FULL_PATH like ''{{DAV_COLLECTION}}%.md'')
            and RES_FULL_PATH = ''{{DAV_COLLECTION}}'' || RES_NAME
            and RES_NAME not like ''._%''
            and RES_NAME not in (''index.vsp'', ''newsletter.vsp'')
          order by RES_MOD_TIME desc, RES_NAME desc) do
    {
    declare s, ext, stem varchar;
    declare dpos int;
    dpos := strrchr (_name, ''.'');
    stem := subseq (_name, 0, dpos);
    ext  := lower (subseq (_name, dpos + 1));
    if (ext = ''html'')
      dict_put (html_stems, stem, 1);
    -- The title only, from DB.DBA.WEBLOG_POST_LIST_TITLE: cached per post
    -- while the post is unchanged, instead of reading the content of every
    -- post on every page view.
    s := null;
    {
      declare exit handler for sqlstate ''*'' { s := _name; };
      s := DB.DBA.WEBLOG_POST_LIST_TITLE (_id, _mod, _name);
    }
    all_rows := vector_concat (all_rows, vector (vector (_name, DB.DBA.WEBLOG_POST_DATE (''{{DAV_COLLECTION}}'' || _name, _id, _mod), s, ext, stem)));
    }
  }
  else
  {
    for (select RES_ID as _id, RES_NAME as _name, RES_MOD_TIME as _mod
           from WS.WS.SYS_DAV_RES
          where (RES_FULL_PATH like ''{{DAV_COLLECTION}}%.html''
              or RES_FULL_PATH like ''{{DAV_COLLECTION}}%.md'')
            and RES_FULL_PATH = ''{{DAV_COLLECTION}}'' || RES_NAME
            and RES_NAME not like ''._%''
            and RES_NAME not in (''index.vsp'', ''newsletter.vsp'')
            and contains (RES_CONTENT, ft_q)
          order by RES_MOD_TIME desc, RES_NAME desc) do
    {
    declare s, ext, stem varchar;
    declare dpos int;
    dpos := strrchr (_name, ''.'');
    stem := subseq (_name, 0, dpos);
    ext  := lower (subseq (_name, dpos + 1));
    if (ext = ''html'')
      dict_put (html_stems, stem, 1);
    -- The title only, from DB.DBA.WEBLOG_POST_LIST_TITLE: cached per post
    -- while the post is unchanged, instead of reading the content of every
    -- post on every page view.
    s := null;
    {
      declare exit handler for sqlstate ''*'' { s := _name; };
      s := DB.DBA.WEBLOG_POST_LIST_TITLE (_id, _mod, _name);
    }
    all_rows := vector_concat (all_rows, vector (vector (_name, DB.DBA.WEBLOG_POST_DATE (''{{DAV_COLLECTION}}'' || _name, _id, _mod), s, ext, stem)));
    }
  }

  -- Newest publish date first (not newest file time).
  {
    declare by_date any;
    declare k int;
    by_date := make_array (length (all_rows) * 2, ''any'');
    for (k := 0; k < length (all_rows); k := k + 1)
    {
      by_date[k * 2] := concat (datestring (all_rows[k][1]), ''|'', all_rows[k][0]);
      by_date[k * 2 + 1] := all_rows[k];
    }
    gvector_sort (by_date, 2, 0, 0);
    for (k := 0; k < length (all_rows); k := k + 1)
      all_rows[k] := by_date[k * 2 + 1];
  }

  -- Pass 2: keep every .html; keep a .md only when no .html counterpart shares its stem
  pinned_posts := vector ();
  posts := vector ();
  for (i := 0; i < length (all_rows); i := i + 1)
  {
    declare r any;
    declare s, t, ext, stem, dav_path, category_val, item_date varchar;
    declare raw_category, raw_pin any;
    declare category_match, semi_pos, cat_count, pin_val int;
    declare one_category, rest_category varchar;
    r    := aref (all_rows, i);
    s    := aref (r, 2);
    ext  := aref (r, 3);
    stem := aref (r, 4);
    if (ext = ''md'' and dict_get (html_stems, stem, null) is not null)
      goto next_row;
    -- Pass 1 already holds the title (DB.DBA.WEBLOG_POST_LIST_TITLE).
    t := s;
    if (t is null or t = '''')
      t := aref (r, 0);
    item_date := sprintf (''%04d-%02d-%02d'', year (aref (r, 1)), month (aref (r, 1)), dayofmonth (aref (r, 1)));
    if (from_date <> '''' and item_date < from_date)
      goto next_row;
    if (to_date <> '''' and item_date > to_date)
      goto next_row;
    dav_path := sprintf (''{{DAV_COLLECTION}}%s'', aref (r, 0));
    raw_pin := null;
    for (select P.PROP_VALUE as _pin
           from WS.WS.SYS_DAV_RES R, WS.WS.SYS_DAV_PROP P
          where R.RES_FULL_PATH = dav_path
            and P.PROP_PARENT_ID = R.RES_ID
            and P.PROP_TYPE = ''R''
            and P.PROP_NAME = ''schema:position'') do
    {
      raw_pin := _pin;
    }
    pin_val := 0;
    if (raw_pin is not null and isstring (raw_pin) and trim (cast (raw_pin as varchar)) <> '''' and trim (cast (raw_pin as varchar)) <> ''0'')
      pin_val := 1;
    raw_category := null;
    for (select P.PROP_VALUE as _cat
           from WS.WS.SYS_DAV_RES R, WS.WS.SYS_DAV_PROP P
          where R.RES_FULL_PATH = dav_path
            and P.PROP_PARENT_ID = R.RES_ID
            and P.PROP_TYPE = ''R''
            and P.PROP_NAME = ''schema:category'') do
    {
      raw_category := _cat;
    }
    category_val := '''';
    if (raw_category is not null and isstring (raw_category))
      category_val := trim (cast (raw_category as varchar));
    category_match := 0;
    if (selected_category = '''')
      category_match := 1;
    if (category_val <> '''')
    {
      rest_category := category_val;
      while (rest_category <> '''')
      {
        semi_pos := strchr (rest_category, '';'');
        if (semi_pos is null)
        {
          one_category := trim (rest_category);
          rest_category := '''';
        }
        else
        {
          one_category := trim (subseq (rest_category, 0, semi_pos));
          rest_category := trim (subseq (rest_category, semi_pos + 1));
        }
        if (one_category <> '''' and length (one_category) > 2)
        {
          has_categories := 1;
          if (one_category = selected_category)
            category_match := 1;
          cat_count := cast (dict_get (category_seen, one_category, 0) as int) + 1;
          dict_put (category_seen, one_category, cat_count);
        }
      }
    }
    all_count := all_count + 1;
    if (selected_category <> '''' and category_match = 0)
      goto next_row;
    if (pin_val)
      pinned_posts := vector_concat (pinned_posts, vector (vector (aref (r, 0), aref (r, 1), t, ext, category_val, item_date, pin_val)));
    else
      posts := vector_concat (posts, vector (vector (aref (r, 0), aref (r, 1), t, ext, category_val, item_date, pin_val)));
next_row: ;
  }
  posts := vector_concat (pinned_posts, posts);

  if (has_categories)
  {
    dict_iter_rewind (category_seen);
    while (dict_iter_next (category_seen, facet_key, facet_value))
    {
      facet_category := cast (facet_key as varchar);
      facet_count := cast (facet_value as int);
      facet_active := '''';
      if (facet_category = selected_category)
        facet_active := '' is-active'';
      category_cloud := concat (category_cloud, sprintf (''<a class="facet-option%V" href="{{PUBLIC_ROUTE}}?category=%U&amp;q=%U&amp;from=%U&amp;to=%U"><span class="facet-name">%V</span><span class="facet-count">%d</span></a>'', facet_active, facet_category, q, from_date, to_date, DB.DBA.WEBLOG_UTF8_DECODE (facet_category), facet_count));
    }
  }

  n := length (posts);
  idx := 0;
  post_selected := 0;
  sel := http_param (''post'');
  if (isstring (sel))
  {
    for (i := 0; i < n; i := i + 1)
    {
      if (aref (aref (posts, i), 0) = sel)
      {
        idx := i;
        post_selected := 1;
      }
    }
  }

  if (feed_type = ''rss'')
  {
    http_header (''Content-Type: application/rss+xml; charset=UTF-8
'');
    http (''<?xml version="1.0" encoding="UTF-8"?>
'');
    http (''<rss version="2.0"><channel>
'');
    http (sprintf (''<title>%V</title>
'', ''{{WEBLOG_TITLE}}''));
    http (sprintf (''<link>%s{{PUBLIC_ROUTE}}</link>
'', site_base));
    http (''<description>{{WEBLOG_TAGLINE}}</description>
'');
    http (''<generator>Virtuoso Server Pages over WebDAV</generator>
'');
    for (i := 0; i < n; i := i + 1)
    {
      declare fname, ftitle varchar;
      fname := aref (aref (posts, i), 0);
      ftitle := aref (aref (posts, i), 2);
      http (''<item>
'');
      http (sprintf (''<title>%V</title>
'', DB.DBA.WEBLOG_UTF8_DECODE (ftitle)));
      http (sprintf (''<link>%s{{PUBLIC_ROUTE}}?post=%U</link>
'', site_base, fname));
      http (sprintf (''<guid isPermaLink="true">%s{{PUBLIC_ROUTE}}?post=%U</guid>
'', site_base, fname));
      http (sprintf (''<description>%V</description>
'', DB.DBA.WEBLOG_UTF8_DECODE (ftitle)));
      http (''</item>
'');
    }
    http (''</channel></rss>
'');
    return;
  }
  if (feed_type = ''atom'')
  {
    http_header (''Content-Type: application/atom+xml; charset=UTF-8
'');
    http (''<?xml version="1.0" encoding="UTF-8"?>
'');
    http (''<feed xmlns="http://www.w3.org/2005/Atom">
'');
    http (sprintf (''<title>%V</title>
'', ''{{WEBLOG_TITLE}}''));
    http (sprintf (''<id>%s{{PUBLIC_ROUTE}}</id>
'', site_base));
    http (sprintf (''<link href="%s{{PUBLIC_ROUTE}}"/>
'', site_base));
    http (sprintf (''<link rel="self" type="application/atom+xml" href="%s{{PUBLIC_ROUTE}}?feed=atom"/>
'', site_base));
    if (n > 0)
    {
      declare umod datetime;
      umod := aref (aref (posts, 0), 1);
      http (sprintf (''<updated>%04d-%02d-%02dT00:00:00Z</updated>
'', year (umod), month (umod), dayofmonth (umod)));
    }
    else
      http (''<updated>2026-01-01T00:00:00Z</updated>
'');
    for (i := 0; i < n; i := i + 1)
    {
      declare fname, ftitle varchar;
      declare fmod datetime;
      fname := aref (aref (posts, i), 0);
      fmod := aref (aref (posts, i), 1);
      ftitle := aref (aref (posts, i), 2);
      http (''<entry>
'');
      http (sprintf (''<title>%V</title>
'', DB.DBA.WEBLOG_UTF8_DECODE (ftitle)));
      http (sprintf (''<id>%s{{PUBLIC_ROUTE}}?post=%U</id>
'', site_base, fname));
      http (sprintf (''<link href="%s{{PUBLIC_ROUTE}}?post=%U"/>
'', site_base, fname));
      http (sprintf (''<updated>%04d-%02d-%02dT00:00:00Z</updated>
'', year (fmod), month (fmod), dayofmonth (fmod)));
      http (sprintf (''<summary>%V</summary>
'', DB.DBA.WEBLOG_UTF8_DECODE (ftitle)));
      http (''</entry>
'');
    }
    http (''</feed>
'');
    return;
  }
  if (feed_type = ''atompub'' or feed_type = ''atomPub'')
  {
    http_header (''Content-Type: application/atomsvc+xml; charset=UTF-8
'');
    http (''<?xml version="1.0" encoding="UTF-8"?>
'');
    http (sprintf (''<service xmlns="http://www.w3.org/2007/app" xmlns:atom="http://www.w3.org/2005/Atom"><workspace><atom:title>%V</atom:title><collection href="%s{{PUBLIC_ROUTE}}"><atom:title>WebDAV Folder</atom:title></collection></workspace></service>
'', ''{{WEBLOG_TITLE}}'', site_base));
    return;
  }
  -- Social and RDFa metadata for the post this page shows (a ?post= link a
  -- crawler follows, or the latest post on the front page).
  declare soc any;
  declare soc_canon, soc_pub, soc_dav varchar;
  declare hd_title, hd_desc any;
  soc := null;
  soc_canon := '''';
  soc_pub := '''';
  soc_dav := '''';
  hd_title := ''{{WEBLOG_TITLE}}'';
  hd_desc := ''{{WEBLOG_TAGLINE}}'';
  if (n > 0 and q = '''')
  {
    declare sn varchar;
    declare sm datetime;
    sn := aref (aref (posts, idx), 0);
    sm := aref (aref (posts, idx), 1);
    soc := DB.DBA.WEBLOG_POST_SOCIAL (''{{DAV_COLLECTION}}'', sn, site_base, aref (aref (posts, idx), 2));
    soc_canon := sprintf (''%s{{PUBLIC_ROUTE}}?post=%U'', site_base, sn);
    soc_dav := sprintf (''%s{{DAV_COLLECTION}}%U'', site_base, sn);
    soc_pub := DB.DBA.WEBLOG_PUBLISHED_ISO (sm, DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (''{{DAV_COLLECTION}}'', ''weblog:timezone'', ''''));
    if (post_selected = 1)
    {
      hd_title := concat (aref (soc, 0), '' | '', ''{{WEBLOG_TITLE}}'');
      if (length (aref (soc, 1)) > 0) hd_desc := aref (soc, 1);
    }
  }
?>
<!DOCTYPE html>
<html lang="en" prefix="og: https://ogp.me/ns# article: https://ogp.me/ns/article# schema: http://schema.org/">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title><?vsp http (sprintf (''%V'', hd_title)); ?></title>
  <meta name="description" content="<?vsp http (sprintf (''%V'', hd_desc)); ?>" />
  <?vsp http (DB.DBA.WEBLOG_POST_HEAD_TAGS (soc, soc_canon, ''{{WEBLOG_TITLE}}'', hd_desc, soc_pub, post_selected, concat (site_base, ''{{PUBLIC_ROUTE}}''))); ?>
  <?vsp http (DB.DBA.WEBLOG_POST_JSONLD (soc, soc_canon, ''{{WEBLOG_TITLE}}'', soc_pub, soc_dav, concat (site_base, ''{{PUBLIC_ROUTE}}''))); ?>
  <link rel="alternate" type="application/rss+xml"  title="<?= ''{{WEBLOG_TITLE}}'' ?> (RSS 2.0)"  href="{{PUBLIC_ROUTE}}?feed=rss" />
  <link rel="alternate" type="application/atom+xml" title="<?= ''{{WEBLOG_TITLE}}'' ?> (Atom 1.0)" href="{{PUBLIC_ROUTE}}?feed=atom" />
  <link rel="service"   type="application/atomsvc+xml" title="AtomPub Service" href="{{PUBLIC_ROUTE}}?feed=atomPub" />
  <?vsp
    declare fav_url varchar;
    fav_url := trim (DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (''{{DAV_COLLECTION}}'', ''weblog:faviconUrl'', ''''));
    if (lower (fav_url) <> ''none'')
    {
      if (fav_url = '''') fav_url := concat (''https:'', ''//'', ''www.openlinksw.com/images/favicon.ico'');
      http (sprintf (''<link rel="icon" href="%V" />'', fav_url));
    }
  ?>
  <style>
    /* Shared, skin-agnostic base -- reset, theme-toggle chrome, feed buttons, newsletter band, footer. */
    * { box-sizing: border-box; }
    a { color: var(--accent); text-decoration: none; }
    a:hover { text-decoration: underline; }
    .feed-buttons { display: flex; flex-wrap: wrap; gap: 0.5rem; align-items: center; }
    .theme-toggle {
      display: inline-flex; align-items: center; justify-content: center;
      width: 2rem; height: 2rem; border: 1px solid var(--border); border-radius: 4px;
      background: var(--accent-soft); color: var(--text); cursor: pointer;
    }
    .theme-toggle:hover { background: var(--accent-quiet); }
    .theme-toggle svg { width: 14px; height: 14px; fill: none; stroke: currentColor; stroke-width: 2; }
    .theme-toggle .sun { display: none; }
    html[data-theme="light"] .theme-toggle .moon { display: none; }
    html[data-theme="light"] .theme-toggle .sun { display: block; }
    .feed-btn {
      display: inline-flex; align-items: center; justify-content: center; gap: 0.35rem;
      min-height: 2rem; font-size: 0.78rem; font-weight: 700;
      padding: 0.38rem 0.72rem; border-radius: 4px;
      color: #fff !important; text-decoration: none !important; white-space: nowrap;
    }
    .feed-btn.rss  { background: var(--rss); }
    .feed-btn.atom { background: var(--accent); }
    .feed-btn.subscribe { background: var(--subscribe); }
    button.feed-btn { border: 0; font: inherit; cursor: pointer; }
    .feed-btn svg { width: 12px; height: 12px; fill: currentColor; flex: 0 0 auto; }
    .post-frame { display: block; width: 100%; height: calc(100vh - 7.5rem); min-height: 420px; border: 0; background: #fff; }
    .a-category { display: none; }
    .newsletter-band {
      max-width: 1380px; margin: 2rem auto 0; padding: 1.75rem 1.5rem;
      border: 1px solid var(--border); border-radius: 8px; background: var(--panel);
      text-align: center; box-shadow: var(--shadow);
    }
    dialog.newsletter-band {
      max-width: 26rem; width: calc(100% - 2.5rem); margin: auto; padding: 2rem 1.5rem 1.5rem;
      border-radius: 12px; box-shadow: 0 20px 50px rgba(0, 0, 0, 0.28); color: var(--text);
      position: relative;
    }
    dialog.newsletter-band::backdrop { background: rgba(10, 14, 20, 0.55); }
    .nl-close {
      position: absolute; top: 0.5rem; right: 0.6rem; width: 2rem; height: 2rem;
      border: 0; border-radius: 50%; background: transparent; color: var(--muted);
      font-size: 1.3rem; line-height: 1; cursor: pointer;
    }
    .nl-close:hover { color: var(--text); background: var(--accent-soft); }
    .newsletter-band h2 { margin: 0 0 0.4rem; font-size: 1.35rem; }
    .newsletter-band p.nl-sub { margin: 0 0 1.1rem; color: var(--muted); }
    .nl-form { display: flex; flex-wrap: wrap; gap: 0.6rem; justify-content: center; align-items: flex-end; }
    .nl-field { display: grid; gap: 0.25rem; text-align: left; }
    .nl-field label { font-size: 0.78rem; color: var(--muted); }
    .nl-field input, .nl-field select {
      min-height: 2.3rem; min-width: 15rem; border: 1px solid var(--border); border-radius: 4px;
      padding: 0.45rem 0.6rem; font: inherit; font-size: 0.9rem; background: #fff; color: #172838;
    }
    .nl-field.nl-country select { width: 15rem; min-width: 15rem; max-width: 100%; }
    .nl-submit {
      min-height: 2.3rem; padding: 0.45rem 1.1rem; border: 0; border-radius: 4px;
      background: var(--accent); color: #fff; font-weight: 700; cursor: pointer;
    }
    .nl-consent { margin: 0.85rem auto 0; max-width: 34rem; font-size: 0.72rem; color: var(--muted); }
    footer.colophon { max-width: 1380px; margin: 0 auto 1.75rem; padding: 0 1.25rem; color: var(--muted); font-size: 0.8rem; }
    .footer-inner { border-top: 1px solid var(--border); padding-top: 1rem; display: flex; flex-wrap: wrap; gap: 0.6rem 1rem; justify-content: space-between; align-items: center; }
    .footer-copy { display: grid; gap: 0.28rem; max-width: 880px; line-height: 1.45; }
    .footer-primary { color: var(--text); font-weight: 650; }
    .footer-provenance { color: var(--muted); }
    .footer-links { display: flex; flex-wrap: wrap; gap: 0.45rem 0.75rem; align-items: center; }
    .footer-links a { font-weight: 650; }
    .virtuoso-badge {
      display: inline-flex; flex-direction: column; align-items: center; justify-content: center; gap: 0.06rem;
      padding: 0.55rem 1.35rem; border: 2px solid var(--accent); border-radius: 50%;
      background: var(--panel); box-shadow: 0 4px 14px rgba(0,0,0,0.14); text-decoration: none !important;
      line-height: 1.05; white-space: nowrap;
    }
    .virtuoso-badge:hover { transform: translateY(-1px); text-decoration: none; }
    .virtuoso-badge .vb-powered { font-size: 0.56rem; font-weight: 650; letter-spacing: 0.14em; text-transform: lowercase; color: var(--muted); }
    .virtuoso-badge .vb-name { font-size: 0.95rem; font-weight: 850; letter-spacing: 0.02em; color: var(--accent); }
  </style>
<?vsp if (skin = ''editorial'') { ?>
  <style>
    /* editorial skin -- single-column magazine layout, serif headlines. */
    :root {
      --accent: #1f4e79; --accent-soft: rgba(31, 78, 121, 0.10); --accent-quiet: rgba(31, 78, 121, 0.22);
      --paper: #faf7f2; --ink: #1c1c1a; --panel: #ffffff; --text: #1c1c1a; --muted: #6b6b64;
      --border: #e7e1d6; --rss: #f26522; --subscribe: #2e7d32; --shadow: 0 10px 28px rgba(28, 28, 26, 0.07);
      --headline: Charter, "Iowan Old Style", "Palatino Linotype", Georgia, "Times New Roman", serif;
      --body-font: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
    }
    @media (prefers-color-scheme: dark) {
      :root:not([data-theme="light"]) {
        --accent: #00b4ff; --accent-soft: rgba(0, 180, 255, 0.12); --accent-quiet: rgba(0, 180, 255, 0.28);
        --paper: #0f1720; --ink: #f1f5f9; --panel: #16212c; --text: #f1f5f9; --muted: #92a3b3;
        --border: rgba(0, 180, 255, 0.20); --shadow: 0 14px 34px rgba(0, 0, 0, 0.4);
      }
    }
    html[data-theme="dark"] {
      --accent: #00b4ff; --accent-soft: rgba(0, 180, 255, 0.12); --accent-quiet: rgba(0, 180, 255, 0.28);
      --paper: #0f1720; --ink: #f1f5f9; --panel: #16212c; --text: #f1f5f9; --muted: #92a3b3;
      --border: rgba(0, 180, 255, 0.20); --shadow: 0 14px 34px rgba(0, 0, 0, 0.4);
    }
    html[data-theme="light"] {
      --accent: #1f4e79; --accent-soft: rgba(31, 78, 121, 0.10); --accent-quiet: rgba(31, 78, 121, 0.22);
      --paper: #faf7f2; --ink: #1c1c1a; --panel: #ffffff; --text: #1c1c1a; --muted: #6b6b64;
      --border: #e7e1d6; --shadow: 0 10px 28px rgba(28, 28, 26, 0.07);
    }
    body { margin: 0; font-family: var(--body-font); background: var(--paper); color: var(--text); line-height: 1.55; }
    header.masthead {
      position: sticky; top: 0; z-index: 20; background: var(--paper);
      border-bottom: 1px solid var(--border); padding: 0.9rem max(1.25rem, calc((100vw - 1080px) / 2));
      display: flex; flex-wrap: wrap; align-items: center; gap: 0.6rem 1rem;
    }
    header.masthead h1 { margin: 0; font-family: var(--headline); font-size: 1.3rem; font-weight: 700; }
    header.masthead h1 a { color: var(--ink); }
    .util-row {
      max-width: 1080px; margin: 0 auto; padding: 0.9rem 1.25rem 0; display: flex; flex-wrap: wrap;
      gap: 0.6rem 0.85rem; align-items: center;
    }
    .util-row form { display: flex; gap: 0.5rem; flex: 1 1 260px; }
    .util-row input[type="search"], .util-row input[type="date"] {
      min-height: 2.15rem; border: 1px solid var(--border); border-radius: 999px; padding: 0.4rem 0.9rem;
      font: inherit; font-size: 0.86rem; background: var(--panel); color: var(--text); flex: 1 1 auto;
    }
    .chip-row { display: flex; flex-wrap: wrap; gap: 0.4rem; }
    .chip {
      display: inline-flex; align-items: center; gap: 0.3rem; border: 1px solid var(--border); border-radius: 999px;
      padding: 0.28rem 0.75rem; font-size: 0.76rem; font-weight: 650; color: var(--text); background: var(--panel);
    }
    .chip.is-active { border-color: var(--accent); background: var(--accent-soft); color: var(--accent); }
    .chip .facet-count { color: var(--muted); font-weight: 500; }
    main.editorial-main { max-width: 1080px; margin: 1.75rem auto 0; padding: 0 1.25rem; }
    .hero { border-bottom: 1px solid var(--border); padding-bottom: 2rem; margin-bottom: 2rem; }
    .hero-kicker {
      display: inline-flex; align-items: center; font-size: 0.72rem; font-weight: 800;
      letter-spacing: 0.09em; text-transform: uppercase; color: var(--accent); margin-bottom: 0.6rem;
    }
    .hero h2 { font-family: var(--headline); font-size: clamp(1.8rem, 1.3rem + 2vw, 2.8rem); line-height: 1.15; margin: 0 0 0.6rem; }
    .hero .post-meta { color: var(--muted); font-size: 0.9rem; margin-bottom: 1.1rem; }
    .hero .post-meta a { color: var(--accent); font-weight: 650; }
    .hero .post-frame { border-radius: 6px; box-shadow: var(--shadow); }
    .grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(240px, 1fr)); gap: 1.1rem; margin-bottom: 2.25rem; }
    .card {
      border: 1px solid var(--border); border-radius: 6px; background: var(--panel); padding: 1.1rem 1.2rem;
      display: flex; flex-direction: column; gap: 0.4rem; box-shadow: var(--shadow);
    }
    .card.current { border-color: var(--accent); box-shadow: inset 0 0 0 1px var(--accent); }
    .card-kicker { font-size: 0.68rem; font-weight: 800; letter-spacing: 0.07em; text-transform: uppercase; color: var(--muted); }
    .card h3 { margin: 0; font-family: var(--headline); font-size: 1.1rem; line-height: 1.3; }
    .card h3 a { color: var(--ink); }
    .results-panel .results-list { list-style: none; margin: 0; padding: 0; }
    .results-panel .results-list li { padding: 0.9rem 0; border-bottom: 1px solid var(--border); }
    .results-panel .results-list a { font-family: var(--headline); font-size: 1.05rem; font-weight: 700; }
    .results-meta { color: var(--muted); font-size: 0.8rem; margin-top: 0.2rem; }
    .newsletter-band { background: var(--panel); }
    .nl-field input, .nl-field select { background: var(--paper); color: var(--text); }
  </style>
<?vsp } else { ?>
  <style>
    /* classic skin -- OpenLink-style two-column layout, sans throughout. */
    :root {
      --accent: #1599d3; --accent-soft: rgba(21, 153, 211, 0.13); --accent-quiet: rgba(92, 201, 232, 0.28);
      --bg: #f5f8fb; --panel: rgba(255, 255, 255, 0.94); --text: #172838; --muted: #637486;
      --border: #d5e3ec; --rss: #f26522; --subscribe: #2e7d32; --shadow: 0 14px 34px rgba(7, 19, 29, 0.10);
    }
    html[data-theme="dark"] {
      --accent: #5cc9e8; --accent-soft: rgba(92, 201, 232, 0.13); --accent-quiet: rgba(92, 201, 232, 0.25);
      --bg: #07131d; --panel: rgba(12, 29, 43, 0.92); --text: #f1f7fb; --muted: #a8bac8;
      --border: rgba(92, 201, 232, 0.18); --shadow: 0 18px 42px rgba(0, 0, 0, 0.36);
    }
    @media (prefers-color-scheme: dark) {
      :root:not([data-theme="light"]) {
        --accent: #5cc9e8; --accent-soft: rgba(92, 201, 232, 0.13); --accent-quiet: rgba(92, 201, 232, 0.25);
        --bg: #07131d; --panel: rgba(12, 29, 43, 0.92); --text: #f1f7fb; --muted: #a8bac8;
        --border: rgba(92, 201, 232, 0.18); --shadow: 0 18px 42px rgba(0, 0, 0, 0.36);
      }
    }
    body { margin: 0; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif; background: var(--bg); color: var(--text); line-height: 1.5; min-height: 100vh; }
    header.masthead {
      position: sticky; top: 0; z-index: 20; background: var(--panel); border-bottom: 1px solid var(--border);
      box-shadow: 0 8px 24px rgba(0,0,0,0.08); padding: 1rem max(1.25rem, calc((100vw - 1380px) / 2));
      display: flex; flex-wrap: wrap; align-items: center; gap: 0.75rem 1rem;
    }
    header.masthead h1 { margin: 0; font-size: 1.35rem; line-height: 1.15; }
    header.masthead h1 a { color: var(--text); }
    header.masthead .tagline { color: var(--muted); font-size: 0.9rem; flex: 1 1 420px; }
    header.masthead .tagline .term-help { border-bottom: 1px dotted currentColor; cursor: help; }
    .layout { display: grid; grid-template-columns: minmax(0, 1fr) minmax(280px, 340px); gap: 1.25rem; max-width: 1380px; margin: 1.5rem auto 1.25rem; padding: 0 1.25rem; align-items: start; }
    @media (max-width: 900px) {
      header.masthead { align-items: flex-start; }
      .layout { grid-template-columns: 1fr; margin-top: 1rem; }
      .feed-buttons { width: 100%; }
      aside.sidebar { position: static; max-height: none; }
      aside.sidebar .panel { max-height: 55vh; }
    }
    article.post { background: var(--panel); border: 1px solid var(--border); border-radius: 6px; overflow: hidden; display: flex; flex-direction: column; box-shadow: var(--shadow); position: relative; }
    article.post.embedded { background: transparent; }
    .post-head { padding: 1.2rem 1.4rem 1rem; border-bottom: 1px solid var(--border); }
    .post-kicker { display: inline-flex; align-items: center; min-height: 1.45rem; font-size: 0.68rem; font-weight: 800; letter-spacing: 0.08em; text-transform: uppercase; color: var(--accent); background: var(--accent-soft); border: 1px solid var(--accent-quiet); border-radius: 3px; padding: 0.18rem 0.5rem; margin-bottom: 0.6rem; }
    .post-head h2 { margin: 0 0 0.45rem; font-size: clamp(1.25rem, 1.1rem + 0.6vw, 1.7rem); line-height: 1.25; }
    .pin-badge { position: relative; display: inline-block; width: 0.66rem; height: 0.66rem; margin-right: 0.34rem; transform: rotate(-22deg); vertical-align: -0.06rem; flex: 0 0 auto; }
    .pin-badge::before { content: ""; position: absolute; width: 0.42rem; height: 0.42rem; left: 0.12rem; top: 0.02rem; border-radius: 50%; background: #ef4444; border: 1px solid rgba(255,255,255,0.92); box-shadow: 0 1px 4px rgba(239,68,68,0.38); }
    .pin-badge::after { content: ""; position: absolute; width: 0.1rem; height: 0.48rem; left: 0.31rem; top: 0.35rem; border-radius: 999px; background: linear-gradient(180deg, #f7d7c4, #805139); }
    .post-status { display: flex; align-items: center; gap: 0.08rem; min-height: 2.15rem; padding: 0.46rem 0.72rem; border-bottom: 1px solid var(--border); background: linear-gradient(90deg, rgba(239,68,68,0.11), rgba(92,201,232,0.06) 62%, transparent); color: var(--muted); font-size: 0.68rem; font-weight: 800; letter-spacing: 0.08em; text-transform: uppercase; }
    article.post.embedded.pinned { background: var(--panel); }
    .post-kicker .pin-badge, .post-status .pin-badge { margin-right: 0.28rem; }
    .post-meta { color: var(--muted); font-size: 0.86rem; }
    .post-meta a { font-weight: 650; color: var(--accent); }
    .post-body { background: #fff; }
    aside.sidebar { display: flex; flex-direction: column; gap: 1rem; position: sticky; top: 5.25rem; max-height: calc(100vh - 6.5rem); min-height: 0; }
    .panel { background: var(--panel); border: 1px solid var(--border); border-radius: 6px; padding: 1rem; box-shadow: var(--shadow); min-height: 0; color: var(--text); }
    aside.sidebar .panel { overflow: auto; scrollbar-width: thin; }
    .panel h3 { margin: 0 0 0.75rem; font-size: 0.74rem; font-weight: 800; letter-spacing: 0.08em; text-transform: uppercase; color: var(--muted); border-bottom: 1px solid var(--border); padding-bottom: 0.55rem; }
    ul.archive { list-style: none; margin: 0; padding: 0; }
    ul.archive li { padding: 0.62rem 0; border-bottom: 1px solid var(--border); }
    ul.archive li:last-child { border-bottom: 0; }
    ul.archive .a-date { display: block; font-size: 0.72rem; color: var(--muted); margin-bottom: 0.16rem; }
    ul.archive li.current { border-left: 3px solid var(--accent); padding-left: 0.65rem; margin-left: -0.65rem; background: var(--accent-soft); }
    ul.archive li.current a { font-weight: 700; }
    ul.archive li.pinned:not(.current) { border-left: 3px solid rgba(239,68,68,0.46); padding-left: 0.65rem; margin-left: -0.65rem; }
    .filter-form { display: grid; gap: 0.55rem; margin-bottom: 0.95rem; }
    .filter-row { display: grid; grid-template-columns: 1fr 1fr; gap: 0.45rem; }
    .filter-label { display: grid; gap: 0.18rem; color: var(--muted); font-size: 0.72rem; }
    .filter-input, .filter-select { width: 100%; min-height: 2.1rem; border: 1px solid var(--border); border-radius: 4px; background: #fff; color: #172838; padding: 0.42rem 0.55rem; font: inherit; font-size: 0.84rem; }
    html[data-theme="dark"] .filter-input, html[data-theme="dark"] .filter-select { background: rgba(7,19,29,0.92); color: #f1f7fb; }
    .filter-actions { display: flex; flex-wrap: wrap; gap: 0.45rem; align-items: center; }
    .filter-submit, .filter-reset { border: 1px solid var(--accent-quiet); border-radius: 4px; padding: 0.34rem 0.55rem; font-weight: 700; cursor: pointer; }
    .filter-submit { background: var(--accent); color: #fff; }
    .filter-reset { background: var(--accent-soft); color: var(--accent); }
    .filter-note { color: var(--muted); font-size: 0.74rem; }
    .facet-box { display: grid; gap: 0.55rem; border-top: 1px solid var(--border); padding-top: 0.75rem; }
    .facet-head { display: flex; justify-content: space-between; gap: 0.75rem; align-items: baseline; }
    .facet-title { color: var(--muted); font-size: 0.72rem; font-weight: 800; letter-spacing: 0.08em; text-transform: uppercase; }
    .facet-clear { color: var(--accent); font-size: 0.72rem; font-weight: 750; }
    .facet-list { display: grid; gap: 0.34rem; max-height: 13.5rem; overflow: auto; padding-right: 0.15rem; scrollbar-width: thin; }
    .facet-option { display: grid; grid-template-columns: minmax(0, 1fr) auto; align-items: center; gap: 0.55rem; min-height: 2rem; border: 1px solid var(--border); border-radius: 4px; background: var(--accent-soft); color: var(--text); padding: 0.34rem 0.45rem 0.34rem 0.55rem; text-decoration: none; }
    .facet-option:hover { border-color: var(--accent-quiet); text-decoration: none; }
    .facet-option.is-active { border-color: var(--accent); box-shadow: inset 3px 0 0 var(--accent); }
    .facet-name { min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-size: 0.76rem; font-weight: 700; }
    .facet-count { min-width: 1.8rem; border-radius: 999px; background: var(--accent-soft); color: var(--accent); font-size: 0.68rem; font-weight: 850; text-align: center; padding: 0.12rem 0.34rem; }
    .facet-option.is-active .facet-count { background: var(--accent); color: #fff; }
    .results-panel { padding: 1.2rem 1.4rem 1.35rem; }
    .results-list { list-style: none; margin: 0; padding: 0; }
    .results-list li { padding: 0.8rem 0; border-bottom: 1px solid var(--border); }
    .results-list a { font-weight: 750; }
    .results-meta { color: var(--muted); font-size: 0.78rem; margin-top: 0.2rem; }
  </style>
<?vsp } ?>
  <script>
  (function () {
    try {
      var stored = window.localStorage.getItem(''weblog-theme'');
      if (stored === ''dark'' || stored === ''light'') document.documentElement.setAttribute(''data-theme'', stored);
    } catch (e) {}
  })();
  </script>
</head>
<body>
<?vsp
  http (''<header class="masthead">'');
  http (sprintf (''<h1><a href="{{PUBLIC_ROUTE}}">%V</a></h1>'', ''{{WEBLOG_TITLE}}''));
  if (skin <> ''editorial'')
    http (''<span class="tagline">{{TAGLINE_HTML}}</span>'');
  http (''<nav class="feed-buttons">'');
  http (''<a class="feed-btn rss" href="{{PUBLIC_ROUTE}}?feed=rss" type="application/rss+xml" title="Subscribe via RSS 2.0"><svg viewBox="0 0 24 24"><path d="M6.18 17.82a2.18 2.18 0 1 1-4.36 0 2.18 2.18 0 0 1 4.36 0zM1.82 8.73v3.27c5.02 0 9.09 4.07 9.09 9.09h3.27c0-6.83-5.53-12.36-12.36-12.36zM1.82 2.18v3.27c8.03 0 14.55 6.52 14.55 14.55h3.27C19.64 10.16 11.66 2.18 1.82 2.18z"/></svg>RSS</a>'');
  http (''<a class="feed-btn atom" href="{{PUBLIC_ROUTE}}?feed=atom" type="application/atom+xml" title="Subscribe via Atom 1.0"><svg viewBox="0 0 24 24"><path d="M6.18 17.82a2.18 2.18 0 1 1-4.36 0 2.18 2.18 0 0 1 4.36 0zM1.82 8.73v3.27c5.02 0 9.09 4.07 9.09 9.09h3.27c0-6.83-5.53-12.36-12.36-12.36zM1.82 2.18v3.27c8.03 0 14.55 6.52 14.55 14.55h3.27C19.64 10.16 11.66 2.18 1.82 2.18z"/></svg>Atom</a>'');
  if (newsletter_enabled = ''true'')
    http (''<button type="button" class="feed-btn subscribe" onclick="document.getElementById(&apos;newsletter&apos;).showModal()" title="Subscribe by email"><svg viewBox="0 0 24 24"><path d="M20 4H4c-1.1 0-2 .9-2 2v12c0 1.1.9 2 2 2h16c1.1 0 2-.9 2-2V6c0-1.1-.9-2-2-2zm0 4l-8 5-8-5V6l8 5 8-5v2z"/></svg>Subscribe</button>'');
  http (''<button class="theme-toggle" type="button" aria-label="Toggle light and dark theme" title="Toggle theme" data-theme-toggle><svg class="moon" viewBox="0 0 24 24" aria-hidden="true"><path d="M21 12.8A8.8 8.8 0 1 1 11.2 3 6.8 6.8 0 0 0 21 12.8z"/></svg><svg class="sun" viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="4"/><path d="M12 2v3M12 19v3M4.2 4.2l2.1 2.1M17.7 17.7l2.1 2.1M2 12h3M19 12h3M4.2 19.8l2.1-2.1M17.7 6.3l2.1-2.1"/></svg></button>'');
  http (''</nav></header>'');
?>
<?vsp if (skin = ''editorial'') { ?>
  <div class="util-row">
    <form method="get" action="{{PUBLIC_ROUTE}}" aria-label="Search and filter posts">
      <input type="search" name="q" value="<?= q ?>" placeholder="Search this DAV collection" aria-label="Search this DAV collection" />
      <input type="date" name="from" value="<?= from_date ?>" title="From date" />
      <input type="date" name="to" value="<?= to_date ?>" title="To date" />
    </form>
<?vsp if (has_categories) { ?>
    <div class="chip-row" aria-label="Filter posts by category">
<?vsp http (replace (replace (category_cloud, ''facet-option'', ''chip''), ''facet-name'', ''chip-name'')); ?>
      <a class="chip" href="{{PUBLIC_ROUTE}}?q=<?= q ?>&amp;from=<?= from_date ?>&amp;to=<?= to_date ?>">All <?= all_count ?></a>
    </div>
<?vsp } ?>
  </div>
  <main class="editorial-main">
<?vsp
  if (n = 0)
  {
    if (filter_active)
      http (''<div class="hero"><h2>No matching posts</h2><p class="post-meta">Adjust the search terms, date range, or category filter.</p></div>'');
    else
      http (''<div class="hero"><h2>No posts yet</h2></div>'');
  }
  else if (filter_active and post_selected = 0)
  {
    http (''<div class="results-panel"><div class="hero-kicker">Search Results</div>'');
    http (sprintf (''<h2 style="font-family:var(--headline);font-size:1.6rem;">%d matching posts</h2>'', n));
    http (''<ul class="results-list">'');
    for (i := 0; i < n; i := i + 1)
    {
      declare rname, rtitle, rdate varchar;
      declare rmod datetime;
      rname := aref (aref (posts, i), 0);
      rmod := aref (aref (posts, i), 1);
      rtitle := aref (aref (posts, i), 2);
      rdate := sprintf (''%s %d, %d'', aref (months, month (rmod) - 1), dayofmonth (rmod), year (rmod));
      http (sprintf (''<li><a href="{{PUBLIC_ROUTE}}?post=%U">%V</a><div class="results-meta">%V</div></li>'', rname, DB.DBA.WEBLOG_UTF8_DECODE (rtitle), rdate));
    }
    http (''</ul></div>'');
  }
  else
  {
    declare cname, ctitle, cext varchar;
    declare cmod datetime;
    declare cdate varchar;
    declare cpin int;
    cname  := aref (aref (posts, idx), 0);
    cmod   := aref (aref (posts, idx), 1);
    ctitle := aref (aref (posts, idx), 2);
    cext   := aref (aref (posts, idx), 3);
    cdate  := sprintf (''%s %d, %d'', aref (months, month (cmod) - 1), dayofmonth (cmod), year (cmod));
    cpin := cast (aref (aref (posts, idx), 6) as int);
    http (''<div class="hero">'');
    if (cpin)
      http (sprintf (''<div class="hero-kicker">Pinned &mdash; %V</div>'', cdate));
    else if (idx = 0)
      http (sprintf (''<div class="hero-kicker">Latest Post &mdash; %V</div>'', cdate));
    else
      http (sprintf (''<div class="hero-kicker">From the Archive &mdash; %V</div>'', cdate));
    http (sprintf (''<h2>%V</h2>'', DB.DBA.WEBLOG_UTF8_DECODE (ctitle)));
    {
      declare permalink_url varchar;
      permalink_url := sprintf (''%s{{DAV_COLLECTION}}%U'', site_base, cname);
      http (DB.DBA.WEBLOG_POST_RDFA (soc, soc_canon, ''{{WEBLOG_TITLE}}'', soc_pub, permalink_url, concat (site_base, ''{{PUBLIC_ROUTE}}'')));
      http (sprintf (''<div class="post-meta">Published %V &middot; <a class="post-permalink" href="%V" target="_top" rel="noopener noreferrer">WebDAV Permalink</a></div>'', cdate, permalink_url));
    }
    if (cext = ''html'')
      http (sprintf (''<iframe class="post-frame" src="{{PUBLIC_ROUTE}}?raw=%U" title="%V" loading="lazy" sandbox="allow-same-origin allow-scripts allow-forms allow-popups allow-popups-to-escape-sandbox allow-top-navigation-by-user-activation"></iframe>'', cname, DB.DBA.WEBLOG_UTF8_DECODE (ctitle)));
    else
      http (sprintf (''<iframe class="post-frame" src="{{PUBLIC_ROUTE}}?raw=%U" title="%V" loading="lazy" sandbox="allow-same-origin allow-scripts allow-forms allow-popups allow-popups-to-escape-sandbox allow-top-navigation-by-user-activation"></iframe>'', cname, DB.DBA.WEBLOG_UTF8_DECODE (ctitle)));
    http (''</div>'');
  }
  if (n > 0)
  {
    http (''<div class="grid">'');
    for (i := 0; i < n; i := i + 1)
    {
      declare aname, atitle, adate varchar;
      declare amod datetime;
      declare apin int;
      declare cardcls varchar;
      aname  := aref (aref (posts, i), 0);
      amod   := aref (aref (posts, i), 1);
      atitle := aref (aref (posts, i), 2);
      apin := cast (aref (aref (posts, i), 6) as int);
      adate  := sprintf (''%s %d, %d'', aref (months, month (amod) - 1), dayofmonth (amod), year (amod));
      cardcls := ''card'';
      if (i = idx and post_selected) cardcls := ''card current'';
      http (sprintf (''<article class="%s">'', cardcls));
      if (apin)
        http (sprintf (''<span class="card-kicker">Pinned &middot; %V</span>'', adate));
      else
        http (sprintf (''<span class="card-kicker">%V</span>'', adate));
      http (sprintf (''<h3><a href="{{PUBLIC_ROUTE}}?post=%U">%V</a></h3>'', aname, DB.DBA.WEBLOG_UTF8_DECODE (atitle)));
      http (''</article>'');
    }
    http (''</div>'');
  }
?>
  </main>
<?vsp } else { ?>
  <div class="layout">
<?vsp
  if (n = 0)
  {
    if (filter_active)
      http (''<article class="post"><div class="post-head"><h2>No matching posts</h2><div class="post-meta">Adjust the search terms, date range, or category filter.</div></div></article>'');
    else
      http (''<article class="post"><div class="post-head"><h2>No posts yet</h2></div></article>'');
  }
  else if (filter_active and post_selected = 0)
  {
    http (''<article class="post"><div class="post-head"><span class="post-kicker">Search Results</span>'');
    http (sprintf (''<h2>%d matching posts</h2>'', n));
    http (''<div class="post-meta">Results are scoped to this WebDAV collection.</div></div><div class="results-panel"><ul class="results-list">'');
    for (i := 0; i < n; i := i + 1)
    {
      declare rname, rtitle, rdate, rcat varchar;
      declare rmod datetime;
      rname := aref (aref (posts, i), 0);
      rmod := aref (aref (posts, i), 1);
      rtitle := aref (aref (posts, i), 2);
      rcat := aref (aref (posts, i), 4);
      rdate := sprintf (''%s %d, %d'', aref (months, month (rmod) - 1), dayofmonth (rmod), year (rmod));
      http (''<li>'');
      http (sprintf (''<a href="{{PUBLIC_ROUTE}}?post=%U">%V</a>'', rname, DB.DBA.WEBLOG_UTF8_DECODE (rtitle)));
      if (rcat <> '''') http (sprintf (''<span class="a-category">%V</span>'', DB.DBA.WEBLOG_UTF8_DECODE (rcat)));
      http (sprintf (''<div class="results-meta">%V</div>'', rdate));
      http (''</li>'');
    }
    http (''</ul></div></article>'');
  }
  else
  {
    declare cname, ctitle, cext varchar;
    declare cmod datetime;
    declare cdate varchar;
    declare cpin int;
    cname  := aref (aref (posts, idx), 0);
    cmod   := aref (aref (posts, idx), 1);
    ctitle := aref (aref (posts, idx), 2);
    cext   := aref (aref (posts, idx), 3);
    cdate  := sprintf (''%s %d, %d'', aref (months, month (cmod) - 1), dayofmonth (cmod), year (cmod));
    cpin := cast (aref (aref (posts, idx), 6) as int);
    if (cpin)
      http (''<article class="post embedded pinned"><div class="post-status" aria-label="Pinned post"><span class="pin-badge" aria-hidden="true"></span><span>Pinned post</span></div>'');
    else
      http (''<article class="post embedded">'');
    {
      declare permalink_url varchar;
      permalink_url := sprintf (''%s{{DAV_COLLECTION}}%U'', site_base, cname);
      http (DB.DBA.WEBLOG_POST_RDFA (soc, soc_canon, ''{{WEBLOG_TITLE}}'', soc_pub, permalink_url, concat (site_base, ''{{PUBLIC_ROUTE}}'')));
      http (sprintf (''<div class="post-meta">Published %V &middot; <a class="post-permalink" href="%V" target="_top" rel="noopener noreferrer">WebDAV Permalink</a></div>'', cdate, permalink_url));
    }
    http (sprintf (''<div class="post-body"><iframe class="post-frame" src="{{PUBLIC_ROUTE}}?raw=%U" title="%V" loading="lazy" sandbox="allow-same-origin allow-scripts allow-forms allow-popups allow-popups-to-escape-sandbox allow-top-navigation-by-user-activation"></iframe></div>'', cname, DB.DBA.WEBLOG_UTF8_DECODE (ctitle)));
    http (''</article>'');
  }
?>
    <aside class="sidebar">
      <div class="panel">
        <h3>Recent Posts (<?= n ?> posts)</h3>
        <form class="filter-form" method="get" action="{{PUBLIC_ROUTE}}" aria-label="Search and filter posts">
          <input class="filter-input" type="search" name="q" value="<?= q ?>" placeholder="Search this DAV collection" aria-label="Search this DAV collection" />
          <div class="filter-row">
            <label class="filter-label">From <input class="filter-input" type="date" name="from" value="<?= from_date ?>" /></label>
            <label class="filter-label">To <input class="filter-input" type="date" name="to" value="<?= to_date ?>" /></label>
          </div>
<?vsp if (has_categories) { ?>
          <div class="facet-box" aria-label="Filter posts by category">
            <div class="facet-head">
              <span class="facet-title">Categories</span>
              <a class="facet-clear" href="{{PUBLIC_ROUTE}}?q=<?= q ?>&amp;from=<?= from_date ?>&amp;to=<?= to_date ?>">All <?= all_count ?></a>
            </div>
            <div class="facet-list">
<?vsp http (category_cloud); ?>
            </div>
          </div>
<?vsp } ?>
          <div class="filter-actions">
            <button class="filter-submit" type="submit">Apply</button>
            <a class="filter-reset" href="{{PUBLIC_ROUTE}}">Reset</a>
          </div>
          <div class="filter-note">Search uses Virtuoso full-text search over this DAV collection.</div>
        </form>
        <ul class="archive">
<?vsp
  for (i := 0; i < n; i := i + 1)
  {
    declare aname, atitle, adate, acategory varchar;
    declare amod datetime;
    declare apin int;
    declare cls varchar;
    aname  := aref (aref (posts, i), 0);
    amod   := aref (aref (posts, i), 1);
    atitle := aref (aref (posts, i), 2);
    acategory := aref (aref (posts, i), 4);
    apin := cast (aref (aref (posts, i), 6) as int);
    adate  := sprintf (''%s %d, %d'', aref (months, month (amod) - 1), dayofmonth (amod), year (amod));
    cls := '''';
    if (i = idx and apin)
      cls := '' class="current pinned"'';
    else if (i = idx)
      cls := '' class="current"'';
    else if (apin)
      cls := '' class="pinned"'';
    http (sprintf (''<li%s>'', cls));
    if (apin)
      http (sprintf (''<span class="a-date"><span class="pin-badge" aria-hidden="true"></span>%V</span>'', adate));
    else
      http (sprintf (''<span class="a-date">%V</span>'', adate));
    http (sprintf (''<a href="{{PUBLIC_ROUTE}}?post=%U">%V</a>'', aname, DB.DBA.WEBLOG_UTF8_DECODE (atitle)));
    if (acategory <> '''')
      http (sprintf (''<span class="a-category">%V</span>'', DB.DBA.WEBLOG_UTF8_DECODE (acategory)));
    http (''</li>'');
  }
?>
        </ul>
      </div>
    </aside>
  </div>
<?vsp } ?>
<?vsp if (newsletter_enabled = ''true'') { ?>
  <dialog id="newsletter" class="newsletter-band" aria-label="Newsletter subscription">
    <button type="button" class="nl-close" aria-label="Close" onclick="document.getElementById(''newsletter'').close()">&times;</button>
    <h2>Get the latest posts in your inbox</h2>
    <p class="nl-sub">Subscribe to this weblog and get new posts delivered to your inbox.</p>
    <form class="nl-form" method="post" action="{{PUBLIC_ROUTE}}">
      <input type="hidden" name="nl_action" value="subscribe" />
      <div style="position:absolute;left:-10000px;top:auto;width:1px;height:1px;overflow:hidden" aria-hidden="true"><label>Leave this field empty <input type="text" name="website" value="" tabindex="-1" autocomplete="off" /></label></div>
      <div class="nl-field">
        <label for="nl-email">Email <span aria-hidden="true">*</span></label>
        <input id="nl-email" type="email" name="email" required="required" placeholder="you@example.com" />
      </div>
      <div class="nl-field nl-country">
        <label for="nl-country">Country (optional)</label>
        <select id="nl-country" name="country">
          <option value="">Prefer not to say</option>
<?vsp
  -- ISO 3166-1 list from DB.DBA.WEBLOG_COUNTRY_LIST (register-weblog-newsletter.sql):
  -- the value posted is the 2-letter code, so WS_COUNTRY never holds free text.
  {
    declare country_list any;
    declare ci int;
    country_list := DB.DBA.WEBLOG_COUNTRY_LIST ();
    for (ci := 0; ci < length (country_list); ci := ci + 2)
      http (sprintf (''<option value="%s">%s</option>'', country_list[ci], country_list[ci + 1]));
  }
?>
        </select>
      </div>
      <button class="nl-submit" type="submit">Subscribe</button>
    </form>
    <p class="nl-consent">By clicking &ldquo;Subscribe&rdquo; you agree to receive email updates about new posts on this weblog. You can unsubscribe at any time via the link in every email.</p>
  </dialog>
<?vsp } ?>

  <footer class="colophon" aria-label="Weblog metadata">
    <div class="footer-inner">
      <div class="footer-copy">
        <span class="footer-primary">Published from <a href="{{PUBLIC_ROUTE}}" target="_top" rel="noopener noreferrer">this WebDAV Folder</a> using <a href="https://virtuoso.openlinksw.com/" target="_blank" rel="noopener noreferrer">OpenLink Virtuoso</a> Server Pages over Virtuoso WebDAV.</span>
        <span class="footer-provenance">Weblog engine by <a href="https://github.com/OpenLinkSoftware/ai-agent-skills/tree/main/weblog-from-webdav" target="_blank" rel="noopener noreferrer">weblog-from-webdav</a>, operated by <a href="https://www.openlinksw.com/" target="_blank" rel="noopener noreferrer">OpenLink Software</a>.</span>
      </div>
      <a class="virtuoso-badge" href="https://virtuoso.openlinksw.com/" target="_blank" rel="noopener noreferrer" title="Powered by OpenLink Virtuoso" aria-label="Powered by OpenLink Virtuoso">
        <span class="vb-powered">powered by</span>
        <span class="vb-name">Virtuoso</span>
      </a>
      <nav class="footer-links" aria-label="Subscription links">
        <a href="{{PUBLIC_ROUTE}}?feed=rss">RSS</a>
        <a href="{{PUBLIC_ROUTE}}?feed=atom">Atom</a>
        <a href="{{PUBLIC_ROUTE}}?feed=atomPub">AtomPub</a>
      </nav>
    </div>
  </footer>

  <script>
  (function () {
    var button = document.querySelector(''[data-theme-toggle]'');
    if (!button) return;
    function currentTheme () {
      var explicitTheme = document.documentElement.getAttribute(''data-theme'');
      if (explicitTheme === ''dark'' || explicitTheme === ''light'') return explicitTheme;
      return window.matchMedia && window.matchMedia(''(prefers-color-scheme: dark)'').matches ? ''dark'' : ''light'';
    }
    button.addEventListener(''click'', function () {
      var next = currentTheme() === ''dark'' ? ''light'' : ''dark'';
      document.documentElement.setAttribute(''data-theme'', next);
      try { window.localStorage.setItem(''weblog-theme'', next); } catch (e) {}
    });
  })();
  </script>
</body>
</html>
<?vsp
  if (page_cache_store = 1)
  {
    declare exit handler for sqlstate ''*'' { ; };
    DB.DBA.WEBLOG_PAGE_CACHE_PUT (''{{DAV_COLLECTION}}'', page_cache_key, page_fp, http_get_string_output ());
  }
?>';

  index_content := replace (index_content, '{{DAV_COLLECTION}}', coll);
  index_content := replace (index_content, '{{PUBLIC_ROUTE}}', route);
  index_content := replace (index_content, '{{ADMIN_ROUTE}}', admin_route);
  index_content := replace (index_content, '{{ACTION_ROUTE}}', action_route);
  -- The title and tagline are spliced into quoted string literals in
  -- index.vsp's own code (the tagline also into an HTML attribute), so a
  -- quote or line break in either breaks the page's compilation -- which
  -- is how a bad title took the openlinksw.com weblog down on 2026-09-27
  -- ("SQ074: syntax error at ';'"). Both are made single-line; the title's
  -- quotes and backslashes are doubled for the literal (%V HTML-escapes it
  -- at request time); the tagline is HTML-escaped, so no raw quote
  -- survives and it is valid in both the attribute and the RSS feed.
  index_content := replace (index_content, '{{WEBLOG_TITLE}}',
    replace (replace (replace (replace (coalesce (weblog_title, ''), chr (13), ' '), chr (10), ' '),
      chr (92), concat (chr (92), chr (92))), '''', ''''''));
  index_content := replace (index_content, '{{WEBLOG_TAGLINE}}',
    replace (replace (replace (replace (replace (replace (replace (replace (coalesce (weblog_tagline, ''),
      chr (13), ' '), chr (10), ' '), '&', '&amp;'), '<', '&lt;'), '>', '&gt;'), '"', '&quot;'), '''', '&#39;'), chr (92), '&#92;'));
  index_content := replace (index_content, '{{TAGLINE_HTML}}', tagline_html);
  index_content := replace (index_content, '{{DEFAULT_SKIN}}', default_skin);

  index_stream := string_output ();
  http (index_content, index_stream);

  -- Upgrades must not be destructive: an existing index.vsp that was NOT
  -- generated by this template (e.g. the hand-authored, single-site
  -- deploy-weblog-opl-site.sql/deploy-weblog-opl-site-facet.sql templates)
  -- must never be silently overwritten by a redeploy/upgrade call -- that
  -- would replace real, deliberately different site content with the
  -- generic one. Every index.vsp this template has ever generated contains
  -- this exact literal comment (grep-checked, not modified by any
  -- {{TOKEN}} substitution). If existing content doesn't contain it, this
  -- collection is either running a different template or something
  -- unrecognized -- refuse rather than guess, unless the caller explicitly
  -- opts in with allow_template_overwrite=1. Skin changes on an existing,
  -- already-deployed-by-this-template collection never need a redeploy at
  -- all: they go through weblog:skin (the admin dashboard's Skin setting),
  -- resolved at request time.
  {
    declare existing_content varchar;
    declare existing_count int;
    existing_content := null;
    existing_count := 0;
    for (select RES_CONTENT as _c from WS.WS.SYS_DAV_RES where RES_FULL_PATH = index_path) do
    {
      existing_count := existing_count + 1;
      existing_content := blob_to_string (_c);
    }
    if (existing_count > 0 and allow_template_overwrite = 0
        and (existing_content is null or strstr (existing_content, 'multi-skin, config-driven') is null))
      signal ('42000', sprintf ('Refusing to overwrite %s -- its existing content does not look like a deploy-weblog-skinned.sql deployment (no matching signature found), so it is likely a different, hand-authored template. To change the skin on an already-deployed collection, use weblog:skin (the admin dashboard''s Skin setting) instead of redeploying -- no redeploy needed. If you are certain you want to replace this collection''s index.vsp with the generic template, call this procedure again with allow_template_overwrite=>1.', index_path));
  }

  DB.DBA.DAV_DELETE_INT (index_path, 1, null, null, 0);
  -- Owner/group MUST be 'dav' (RES_OWNER=2) for Virtuoso to execute a .vsp
  -- resource rather than serve it as raw static source -- see
  -- agent-rdf-memory/howto/osdi-vsp-execution-registration.ttl. This is
  -- independent of dav_user, which only controls VHOST vsp_user (the SQL
  -- identity the script runs AS) and the pin-seeding DAV_PROP_SET call.
  rc := DB.DBA.DAV_RES_UPLOAD_STRSES_INT (index_path, index_stream, 'text/html', '111101101R', 'dav', 'dav', null, null, 0);
  if (rc < 0)
    signal ('42000', sprintf ('DAV upload failed for %s, rc=%d', index_path, rc));
  -- Re-assert RES_PERMS explicitly: confirmed live on a real instance that
  -- the perms argument above did NOT take effect (RES_OWNER/RES_GROUP were
  -- applied correctly as 'dav', but RES_PERMS came back as a plain default
  -- '110100100' -- rw-r--r--, no world-execute -- instead of the requested
  -- '111101101' -- rwxr-xr-x). World lost execute, so every request that
  -- Digest-authenticated on the action route (falling into the "world"
  -- permission bucket, since it matches neither RES_OWNER nor RES_GROUP)
  -- got served index.vsp's raw, uncompiled source instead of having it
  -- execute -- identical symptom to the documented restrictive-permissions
  -- constraint, but caused by this silent reset rather than a deliberately
  -- restrictive upload. This UPDATE is the actual word on RES_PERMS
  -- regardless of what upload the resource went through.
  update WS.WS.SYS_DAV_RES set RES_PERMS = '111101101R' where RES_FULL_PATH = index_path;

  -- Seed the default pin when no explicit schema:position pin exists yet.
  DB.DBA.TMP_DEPLOY_WEBLOG_SKINNED_DEFAULT_PIN (coll, dav_user);

  -- Record the public route as a collection property so code with no HTTP
  -- request context (the newsletter digest scheduler) can still build
  -- correct public links back into this weblog.
  {
    -- Written with DAV_PROP_SET_INT (no per-user auth) rather than
    -- DAV_PROP_SET as dav_user: the latter needs dav_user's SQL password
    -- hash and silently writes nothing when that doesn't resolve or is
    -- rejected -- on UB weblog:adminCollection was never recorded that way,
    -- so the dashboard refresh then refused to run. Any error code fails
    -- the deploy instead of being ignored.
    -- weblog:adminDavUser is kept in sync with dav_user: WEBLOG_ADMIN_AUTH_FN
    -- reads it to decide who may authenticate as this collection's admin.
    declare props any;
    declare pi, prc int;
    props := vector ('weblog:publicRoute', route,
                     'weblog:actionRoute', action_route,
                     'weblog:adminDavUser', dav_user,
                     'weblog:adminCollection', admin_coll);
    for (pi := 0; pi < length (props); pi := pi + 2)
    {
      prc := DB.DBA.DAV_PROP_SET_INT (coll, props[pi], props[pi + 1], null, null, 0, 0, 1);
      if (not isinteger (prc) or prc < 0)
        signal ('42000', sprintf ('Could not record %s on %s (DAV error %s).', props[pi], coll, cast (prc as varchar)));
    }
    -- The masthead settings too, so a later DB.DBA.WEBLOG_UPGRADE needs only
    -- the collection and the public URL. Best effort: a failure here must
    -- not fail the deploy (WEBLOG_UPGRADE falls back to reading them from
    -- index.vsp).
    props := vector ('weblog:title', coalesce (weblog_title, ''),
                     'weblog:tagline', coalesce (weblog_tagline, ''),
                     'weblog:taglineLinkUrl', coalesce (tagline_link_url, ''),
                     'weblog:taglineLinkText', coalesce (tagline_link_text, ''),
                     'weblog:taglineHelpTerm', coalesce (tagline_help_term, ''),
                     'weblog:taglineHelpText', coalesce (tagline_help_text, ''),
                     'weblog:adminHost', coalesce (uriqa_host, ''));
    for (pi := 0; pi < length (props); pi := pi + 2)
    {
      declare exit handler for sqlstate '*' { ; };
      DB.DBA.DAV_PROP_SET_INT (coll, props[pi], props[pi + 1], null, null, 0, 0, 1);
    }
  }

  -- Admin collection: owner dav_user, group WEBLOG_OPERATOR, no world bits.
  -- DAV owner/group arguments must be numeric U_IDs for a role: passing the
  -- role NAME silently stores COL_GROUP/RES_GROUP = -12 (verified live).
  -- Permissions are re-applied on every deploy so a hand-loosened
  -- collection is put back.
  {
    declare exit handler for sqlstate '*' { ; };
    exec ('create role WEBLOG_OPERATOR');
  }
  operator_gid := (select U_ID from DB.DBA.SYS_USERS where U_NAME = 'WEBLOG_OPERATOR' and U_IS_ROLE = 1);
  owner_uid := (select U_ID from DB.DBA.SYS_USERS where U_NAME = dav_user);
  if (operator_gid is null or owner_uid is null)
    signal ('42000', sprintf ('Cannot resolve owner %s or role WEBLOG_OPERATOR for the admin collection.', dav_user));
  admin_col_id := DB.DBA.DAV_SEARCH_ID (admin_coll, 'C');
  if (not isinteger (admin_col_id) or admin_col_id < 0)
  {
    admin_col_id := DB.DBA.DAV_COL_CREATE_INT (admin_coll, '111111000N', owner_uid, operator_gid, null, null, 0, 0, 0);
    if (not isinteger (admin_col_id) or admin_col_id < 0)
      signal ('42000', sprintf ('Could not create admin collection %s (rc=%s) -- does its parent collection exist?', admin_coll, cast (admin_col_id as varchar)));
  }
  update WS.WS.SYS_DAV_COL set COL_OWNER = owner_uid, COL_GROUP = operator_gid, COL_PERMS = '111111000N' where COL_ID = admin_col_id;

  -- dashboard.vsp: the admin route's page. It only calls
  -- DB.DBA.WEBLOG_ADMIN_DASHBOARD_PAGE, which does the sign-in check and
  -- then reads the locked dashboard.html, so the page itself holds nothing
  -- secret and is world-executable like index.vsp. Owned by dav, like
  -- index.vsp: DAV serves a .vsp owned by another account as raw source.
  {
    declare dash_vsp any;
    dash_vsp := string_output ();
    http (sprintf ('<?vsp DB.DBA.WEBLOG_ADMIN_DASHBOARD_PAGE (''%s''); ?>', replace (coll, '''', '''''')), dash_vsp);
    rc := DB.DBA.DAV_RES_UPLOAD_STRSES_INT (concat (admin_coll, 'dashboard.vsp'), dash_vsp, 'text/html', '111101101N', 'dav', 'dav', null, null, 0);
    if (not isinteger (rc) or rc < 0)
      signal ('42000', sprintf ('Could not write %sdashboard.vsp (rc=%s).', admin_coll, cast (rc as varchar)));
    if (dav_user <> 'dba')
    {
      declare exit handler for sqlstate '*' { ; };
      exec (sprintf ('grant execute on DB.DBA.WEBLOG_ADMIN_DASHBOARD_PAGE to "%I"', dav_user));
    }
  }

  -- A dashboard.html left in the public collection by an earlier deploy is
  -- publicly readable (and holds subscriber names/emails) -- remove it.
  DB.DBA.DAV_DELETE_INT (coll || 'dashboard.html', 1, null, null, 0);

  -- Map public_route as a VSP-enabled DAV directory serving this collection.
  for (select distinct HP_LISTEN_HOST as _lh, HP_HOST as _vh
         from DB.DBA.HTTP_PATH where HP_LPATH in ('/DAV', '/public_home') and HP_LISTEN_HOST <> '') do
  -- Listener-less ('' lhost) rows are skipped: VHOST_REMOVE cannot delete a
  -- row with an empty lhost/vhost (verified live), so redefining a route
  -- there on redeploy always fails with SR197 Non unique primary key.
  {
    declare tls any;
    -- On a database-defined TLS listener (e.g. Conductor's :443) every
    -- route must be SSL and carry the listener's TLS options.
    tls := DB.DBA.WEBLOG_LISTENER_TLS_OPTS (_lh);
    DB.DBA.TMP_DEPLOY_WEBLOG_SKINNED_VHOST_REMOVE (_lh, _vh, route);
    DB.DBA.TMP_DEPLOY_WEBLOG_SKINNED_VHOST_REMOVE (_lh, _vh, subseq (route, 0, length (route) - 1));
    DB.DBA.VHOST_DEFINE (lhost=>_lh, vhost=>_vh, lpath=>route,
                         ppath=>coll,
                         is_dav=>1,
                         is_brws=>0,
                         def_page=>'index.vsp',
                         vsp_user=>dav_user,
                         ses_vars=>0,
                         sec=>case when tls is null then null else 'SSL' end,
                         auth_opts=>tls,
                         opts=>vector ('browse_sheet', '', 'noinherit', 'yes'),
                         is_default_host=>0);

    -- Clear any older admin-route definition on every host pair (earlier
    -- versions defined it everywhere, pointing at the public collection);
    -- it is redefined once, TLS-only, after this loop.
    DB.DBA.TMP_DEPLOY_WEBLOG_SKINNED_VHOST_REMOVE (_lh, _vh, admin_route);
    DB.DBA.TMP_DEPLOY_WEBLOG_SKINNED_VHOST_REMOVE (_lh, _vh, admin_lpath);

    DB.DBA.TMP_DEPLOY_WEBLOG_SKINNED_VHOST_REMOVE (_lh, _vh, action_route);
    DB.DBA.TMP_DEPLOY_WEBLOG_SKINNED_VHOST_REMOVE (_lh, _vh, subseq (action_route, 0, length (action_route) - 1));
    DB.DBA.VHOST_DEFINE (lhost=>_lh, vhost=>_vh, lpath=>action_route,
                         ppath=>coll,
                         is_dav=>1,
                         is_brws=>0,
                         def_page=>'index.vsp',
                         vsp_user=>dav_user,
                         realm=>action_realm,
                         auth_fn=>'DB.DBA.WEBLOG_ADMIN_AUTH_FN',
                         sec=>case when tls is null then 'digest' else 'SSL' end,
                         auth_opts=>tls,
                         ses_vars=>0,
                         opts=>action_opts,
                         is_default_host=>0);
  }

  DB.DBA.TMP_DEPLOY_WEBLOG_SKINNED_VHOST_REMOVE (admin_lhost, uriqa_host, admin_route);
  DB.DBA.TMP_DEPLOY_WEBLOG_SKINNED_VHOST_REMOVE (admin_lhost, uriqa_host, admin_lpath);
  DB.DBA.VHOST_DEFINE (lhost=>admin_lhost,
                       vhost=>uriqa_host,
                       lpath=>admin_lpath,
                       ppath=>admin_coll,
                       is_dav=>1,
                       is_brws=>0,
                       def_page=>'dashboard.vsp',
                       vsp_user=>dav_user,
                       ses_vars=>0,
                       sec=>'SSL',
                       auth_opts=>DB.DBA.WEBLOG_LISTENER_TLS_OPTS (admin_lhost),
                       opts=>vector ('browse_sheet', '', 'noinherit', 'yes'),
                       is_default_host=>0);

  -- Seed dashboard.html immediately so the admin route isn't empty before
  -- the first scheduled refresh, and make sure the digest actually has a
  -- schedule (defaulting to weekly) so it is not silently unscheduled after
  -- a deploy. Both guarded: register-weblog-newsletter.sql is an optional
  -- add-on and may not be installed yet. Only schedules the digest if no
  -- event by this deterministic name exists yet -- never clobbers an
  -- interval the operator already changed from the dashboard.
  -- A failed dashboard refresh is reported in the result, not swallowed --
  -- an empty admin route with a "successful" deploy is what hid the UB
  -- failure.
  dashboard_status := 'newsletter add-on not installed';
  if ((select count (*) from DB.DBA.SYS_PROCEDURES where P_NAME = 'DB.DBA.WEBLOG_DASHBOARD_REFRESH') > 0)
  {
    declare exit handler for sqlstate '*' { dashboard_status := concat ('FAILED: ', __SQL_MESSAGE); };
    DB.DBA.WEBLOG_DASHBOARD_REFRESH (coll);
    dashboard_status := 'refreshed';
  }
  {
    declare exit handler for sqlstate '*' { ; };
    if ((select count (*) from DB.DBA.SYS_PROCEDURES where P_NAME = 'DB.DBA.WEBLOG_NEWSLETTER_SCHEDULE_DIGEST') > 0
        and (select count (*) from DB.DBA.SYS_SCHEDULED_EVENT where SE_NAME = sprintf ('weblog-newsletter-digest:%s', coll)) = 0)
      DB.DBA.WEBLOG_NEWSLETTER_SCHEDULE_DIGEST (sprintf ('weblog-newsletter-digest:%s', coll), coll, 10080);
  }
  -- Keep the cached front page current in the background (see
  -- WEBLOG_PAGE_CACHE_WARM): checked every minute, rebuilt only on change.
  {
    declare exit handler for sqlstate '*' { ; };
    insert replacing DB.DBA.SYS_SCHEDULED_EVENT (SE_NAME, SE_START, SE_INTERVAL, SE_SQL)
      values (sprintf ('weblog-page-cache-warm:%s', coll), now (), 1,
              sprintf ('DB.DBA.WEBLOG_PAGE_CACHE_WARM (''%s'')', replace (coll, '''', '''''')));
  }

  return sprintf ('{"ok":true,"dav_collection":"%V","public_route":"%V","skin":"%V","admin_collection":"%V","dashboard_url":"https://%V%V%V","action_route":"%V","admin_dav_user":"%V","dashboard":"%V"}', coll, route, default_skin, admin_coll, uriqa_host, case when ssl_port = '443' then '' else concat (':', ssl_port) end, admin_route, action_route, dav_user, dashboard_status);
}
;

-- ==========================================================================
-- One entry point for any weblog -- fresh install or upgrade: needs only the
-- DAV collection and the weblog's public URL. A fresh install can also give
-- its masthead (weblog_title, weblog_tagline, tagline link and help
-- tooltip); a value given here always wins, blank means recorded / current
-- page / default. A collection that does not exist yet is created.
--
--   select DB.DBA.WEBLOG_UPGRADE ('/DAV/demos/daas/', 'https://linkeddata.uriburner.com/weblog/');
--
-- Everything else is looked up rather than supplied:
--   route, host          -> parsed from public_url
--   title, tagline, tagline link, tagline help tooltip, admin host
--                        -> the weblog:* properties every deploy now records
--                           on the collection; for a collection deployed
--                           before they were recorded (or by a hand-built
--                           template), read from its current index.vsp
--   admin user, admin collection, skin
--                        -> weblog:adminDavUser / weblog:adminCollection /
--                           weblog:skin, recorded by earlier deploys; else
--                           'dba', the deploy's own default location, and
--                           'classic'
-- The current index.vsp and dashboard.html are backed up into
-- DB.DBA.WEBLOG_UPGRADE_BACKUP first.
--
-- allow_template_overwrite: the one deliberate yes. An index.vsp not
-- generated by this template (e.g. deploy-weblog-opl-site-facet.sql) is
-- never replaced without it.
-- dry_run => 1 returns the resolved plan without changing anything.
-- admin_collection overrides where the admin dashboard lives (only needed
-- the first time; later upgrades reuse the recorded location).
-- ==========================================================================

-- JSON string escaping for the plan / result report.
CREATE PROCEDURE DB.DBA.WEBLOG_UPGRADE_JSON_STR (IN s ANY)
{
  if (s is null) return 'null';
  s := cast (s as varchar);
  s := replace (s, chr (92), concat (chr (92), chr (92)));
  s := replace (s, '"', concat (chr (92), '"'));
  s := replace (s, chr (10), ' ');
  s := replace (s, chr (13), ' ');
  return concat ('"', s, '"');
}
;

-- Read title / tagline / link / help tooltip from an existing index.vsp.
-- Returns vector (title, tagline, link_url, link_text, help_term,
-- help_text); any element is null when not found. Handles both this
-- template's output (current and older) and the hand-built
-- deploy-weblog-opl-site*.sql pages.
CREATE PROCEDURE DB.DBA.WEBLOG_UPGRADE_SCAN_INDEX (IN idx VARCHAR)
{
  declare title, tagline, link_url, link_text, help_term, help_text, inner_html, html_only VARCHAR;
  declare p, q, s, depth, pos, next_open, next_close, guard int;
  title := null; tagline := null; link_url := null; link_text := null; help_term := null; help_text := null;
  if (idx is null or idx = '') return vector (null, null, null, null, null, null);

  -- Title. This template writes <title><?= 'Title' ?></title> (quotes
  -- doubled inside); a hand-built page has a literal <title>. Feed and
  -- post-title code also contains <title> (e.g. <title>%V</title>), so take
  -- the first literal one that is plain text.
  p := strstr (idx, '<title><?= ''');
  if (p is not null)
  {
    q := strstr (subseq (idx, p + 12), ''' ?></title>');
    if (q is not null)
      title := replace (subseq (idx, p + 12, p + 12 + q), '''''', '''');
  }
  if (title is null)
  {
    -- Only the page's own markup: drop every <?vsp ... ?> / <?= ... ?>
    -- block first. VSP code is full of <title> strings that are not the
    -- page title -- feed output, and post-title extraction such as
    -- replace (t, '<title>', '') -- and taking one of those as the title
    -- broke the openlinksw.com weblog on 2026-09-27.
    html_only := idx;
    guard := 0;
    while (guard < 5000)
    {
      guard := guard + 1;
      p := strstr (html_only, '<?');
      if (p is null) goto code_stripped;
      q := strstr (subseq (html_only, p + 2), '?>');
      if (q is null)
      {
        html_only := subseq (html_only, 0, p);
        goto code_stripped;
      }
      html_only := concat (subseq (html_only, 0, p), subseq (html_only, p + 2 + q + 2));
    }
code_stripped:
    pos := 0;
    guard := 0;
    while (title is null and guard < 200)
    {
      guard := guard + 1;
      p := strstr (subseq (html_only, pos), '<title>');
      if (p is null) goto title_done;
      p := p + pos + 7;
      q := strstr (subseq (html_only, p), '</title>');
      if (q is null) goto title_done;
      s := p + q;
      if (q > 0 and strchr (subseq (html_only, p, s), '<') is null and strstr (subseq (html_only, p, s), '%') is null
          and strstr (subseq (html_only, p, s), '{{') is null and strchr (subseq (html_only, p, s), chr (10)) is null
          and strchr (subseq (html_only, p, s), '''') is null)
        title := DB.DBA.WEBLOG_HTML_UNESCAPE (trim (subseq (html_only, p, s)));
      pos := s;
    }
  }
title_done:

  -- Tagline span, matched with nesting (it may contain a help-tooltip span).
  p := strstr (idx, '<span class="tagline">');
  if (p is not null)
  {
    p := p + 22;
    pos := p;
    depth := 1;
    guard := 0;
    while (depth > 0 and guard < 200)
    {
      guard := guard + 1;
      next_open := strstr (subseq (idx, pos), '<span');
      next_close := strstr (subseq (idx, pos), '</span>');
      if (next_close is null) goto span_done;
      if (next_open is not null and next_open < next_close)
      {
        depth := depth + 1;
        pos := pos + next_open + 5;
      }
      else
      {
        depth := depth - 1;
        pos := pos + next_close + 7;
      }
    }
    inner_html := subseq (idx, p, pos - 7);
    -- Help tooltip: <span class="term-help" title="...">term</span>
    s := strstr (inner_html, '<span class="term-help" title="');
    if (s is not null)
    {
      q := strstr (subseq (inner_html, s + 31), '"');
      if (q is not null)
      {
        help_text := DB.DBA.WEBLOG_HTML_UNESCAPE (subseq (inner_html, s + 31, s + 31 + q));
        p := strstr (subseq (inner_html, s), '>');
        next_close := strstr (subseq (inner_html, s), '</span>');
        if (p is not null and next_close is not null and next_close > p)
        {
          help_term := DB.DBA.WEBLOG_HTML_UNESCAPE (subseq (inner_html, s + p + 1, s + next_close));
          inner_html := concat (subseq (inner_html, 0, s), subseq (inner_html, s + p + 1, s + next_close),
            subseq (inner_html, s + next_close + 7));
        }
      }
    }
    -- Trailing link: the last <a href="...">text</a> in the span.
    s := null;
    pos := 0;
    guard := 0;
    while (guard < 50)
    {
      guard := guard + 1;
      p := strstr (subseq (inner_html, pos), '<a ');
      if (p is null) goto last_a_done;
      s := pos + p;
      pos := s + 3;
    }
last_a_done:
    if (s is not null)
    {
      p := strstr (subseq (inner_html, s), 'href="');
      next_close := strstr (subseq (inner_html, s), '</a>');
      if (p is not null and next_close is not null and p < next_close)
      {
        q := strstr (subseq (inner_html, s + p + 6), '"');
        link_url := DB.DBA.WEBLOG_HTML_UNESCAPE (subseq (inner_html, s + p + 6, s + p + 6 + q));
        q := strstr (subseq (inner_html, s), '>');
        link_text := DB.DBA.WEBLOG_HTML_UNESCAPE (trim (regexp_replace (subseq (inner_html, s + q + 1, s + next_close), '<[^>]*>', '', 1, null)));
        inner_html := concat (subseq (inner_html, 0, s), subseq (inner_html, s + next_close + 4));
      }
    }
    -- An older deploy of this template wrote the tagline through %V, so the
    -- span source holds a placeholder, not the text; the meta description
    -- below has it verbatim instead.
    if (strstr (inner_html, '%V') is null and strstr (inner_html, '{{') is null)
    {
      tagline := regexp_replace (inner_html, '<[^>]*>', '', 1, null);
      tagline := trim (regexp_replace (DB.DBA.WEBLOG_HTML_UNESCAPE (tagline), '[ \t\r\n]+', ' ', 1, null));
      if (tagline = '') tagline := null;
    }
  }
span_done:
  if (tagline is null)
  {
    p := strstr (idx, '<meta name="description" content="');
    if (p is not null)
    {
      q := strstr (subseq (idx, p + 34), '"');
      if (q is not null and q > 0 and strstr (subseq (idx, p + 34, p + 34 + q), '{{') is null)
        tagline := DB.DBA.WEBLOG_HTML_UNESCAPE (trim (subseq (idx, p + 34, p + 34 + q)));
    }
  }
  if (link_url = '') link_url := null;
  if (link_text = '') link_text := null;
  return vector (title, tagline, link_url, link_text, help_term, help_text);
}
;

CREATE PROCEDURE DB.DBA.WEBLOG_UPGRADE
  (
    IN dav_collection VARCHAR,
    IN public_url VARCHAR,
    IN allow_template_overwrite INTEGER := 0,
    IN dry_run INTEGER := 0,
    IN admin_collection VARCHAR := null,
    IN weblog_title VARCHAR := null,
    IN weblog_tagline VARCHAR := null,
    IN tagline_link_url VARCHAR := null,
    IN tagline_link_text VARCHAR := null,
    IN tagline_help_term VARCHAR := null,
    IN tagline_help_text VARCHAR := null
  )
{
  declare coll, url, rest, host, route, idx, dash, dav_user, admin_coll, admin_host, skin, backup_note VARCHAR;
  declare recorded_route, is_template, coll_note VARCHAR;
  declare scan, vals, srcs, names, props, defaults, given any;
  declare p, i int;
  declare deploy_result any;

  coll := trim (coalesce (dav_collection, ''));
  if (coll = '')
    signal ('22023', 'WEBLOG_UPGRADE: dav_collection is required (e.g. /DAV/demos/daas/).');
  if (subseq (coll, length (coll) - 1) <> '/') coll := coll || '/';
  -- Fresh install: a collection that does not exist yet is created (its
  -- parent must exist) -- on a dry run it is only reported.
  coll_note := 'existing';
  if (DB.DBA.DAV_SEARCH_ID (coll, 'C') <= 0)
  {
    coll_note := 'created';
    if (dry_run = 0)
    {
      declare crc any;
      crc := DB.DBA.DAV_COL_CREATE_INT (coll, '110100100R', 'dba', 'administrators', null, null, 0, 0, 0);
      if (not isinteger (crc) or crc < 0)
        signal ('22023', sprintf ('WEBLOG_UPGRADE: DAV collection %s does not exist and could not be created (DAV error %s) -- does its parent collection exist?', coll, cast (crc as varchar)));
    }
    else
      coll_note := 'will be created';
  }

  -- Route and host from the public URL (scheme optional).
  url := trim (coalesce (public_url, ''));
  p := strstr (url, '://');
  rest := case when p is null then url else subseq (url, p + 3) end;
  p := strchr (rest, '?'); if (p is not null) rest := subseq (rest, 0, p);
  p := strchr (rest, '#'); if (p is not null) rest := subseq (rest, 0, p);
  p := strchr (rest, '/');
  if (p is null or p = 0)
    signal ('22023', sprintf ('WEBLOG_UPGRADE: public_url "%s" needs a host and the weblog path, e.g. https://example.org/weblog/.', url));
  host := subseq (rest, 0, p);
  route := subseq (rest, p);
  if (subseq (route, length (route) - 1) <> '/') route := route || '/';
  if (route = '/')
    signal ('22023', 'WEBLOG_UPGRADE: the weblog must live under a path (e.g. /weblog/), not the site root.');
  if (strchr (host, ':') is not null) host := subseq (host, 0, strchr (host, ':'));

  idx := null;
  for (select blob_to_string (RES_CONTENT) as _c from WS.WS.SYS_DAV_RES where RES_FULL_PATH = coll || 'index.vsp') do
  {
    idx := _c;
  }
  is_template := case when idx is null then 'none' when strstr (idx, 'multi-skin, config-driven') is not null then 'yes' else 'no' end;
  scan := DB.DBA.WEBLOG_UPGRADE_SCAN_INDEX (idx);

  -- Recorded property first, then the current index.vsp, then a default.
  names := vector ('title', 'tagline', 'taglineLinkUrl', 'taglineLinkText', 'taglineHelpTerm', 'taglineHelpText');
  defaults := vector ('WebDAV Weblog', 'A configurable, skinnable weblog view of a WebDAV folder.', null, null, null, null);
  given := vector (weblog_title, weblog_tagline, tagline_link_url, tagline_link_text, tagline_help_term, tagline_help_text);
  vals := make_array (6, 'any');
  srcs := make_array (6, 'any');
  for (i := 0; i < 6; i := i + 1)
  {
    declare rec, giv VARCHAR;
    -- A value given to this call wins (a fresh install's masthead, or a
    -- deliberate change); single-line text only, like every source.
    giv := trim (coalesce (cast (given[i] as varchar), ''));
    if (giv <> '' and (strchr (giv, chr (10)) is not null or strchr (giv, chr (13)) is not null or length (giv) > 500))
      giv := '';
    rec := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, concat ('weblog:', names[i]), '');
    -- Masthead values are single-line text; anything else is discarded
    -- (e.g. the code fragment a faulty scan recorded as weblog:title on
    -- openlinksw.com, 2026-09-27) and the next source is used instead.
    if (rec <> '' and (strchr (rec, chr (10)) is not null or strchr (rec, chr (13)) is not null or length (rec) > 500))
      rec := '';
    if (scan[i] is not null and (strchr (scan[i], chr (10)) is not null or strchr (scan[i], chr (13)) is not null or length (scan[i]) > 500))
      aset (scan, i, null);
    if (giv <> '')
    {
      aset (vals, i, giv);
      aset (srcs, i, 'given');
    }
    else if (rec <> '')
    {
      aset (vals, i, rec);
      aset (srcs, i, 'recorded');
    }
    else if (scan[i] is not null)
    {
      aset (vals, i, scan[i]);
      aset (srcs, i, 'current index.vsp');
    }
    else
    {
      aset (vals, i, defaults[i]);
      aset (srcs, i, case when defaults[i] is null then 'none' else 'default' end);
    }
  }
  dav_user := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:adminDavUser', 'dba');
  admin_coll := trim (coalesce (admin_collection, ''));
  if (admin_coll = '') admin_coll := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:adminCollection', '');
  admin_host := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:adminHost', host);
  skin := lower (DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:skin', 'classic'));
  if (skin <> 'editorial') skin := 'classic';
  recorded_route := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:publicRoute', '');

  if (dry_run = 0 and is_template = 'no' and allow_template_overwrite = 0)
    signal ('42000', sprintf ('WEBLOG_UPGRADE: %sindex.vsp was not generated by this template (hand-built, e.g. deploy-weblog-opl-site-facet.sql). Review the plan with dry_run=>1, then rerun with allow_template_overwrite=>1 to replace it -- it is backed up first, and posts, categories and pins are kept.', coll));

  if (dry_run = 0)
  {
    -- Back up what this run replaces.
    {
      declare exit handler for sqlstate '*' { ; };
      exec ('create table DB.DBA.WEBLOG_UPGRADE_BACKUP (WUB_ID INTEGER IDENTITY, WUB_DAV_COLLECTION VARCHAR, WUB_RES_NAME VARCHAR, WUB_RES_CONTENT LONG VARCHAR, WUB_BACKED_UP_AT DATETIME, PRIMARY KEY (WUB_ID))');
    }
    backup_note := '';
    for (select RES_NAME as _n, RES_CONTENT as _c from WS.WS.SYS_DAV_RES
          where RES_FULL_PATH = coll || 'index.vsp'
             or (admin_coll <> '' and RES_FULL_PATH = admin_coll || 'dashboard.html')) do
    {
      exec ('insert into DB.DBA.WEBLOG_UPGRADE_BACKUP (WUB_DAV_COLLECTION, WUB_RES_NAME, WUB_RES_CONTENT, WUB_BACKED_UP_AT) values (?, ?, ?, now ())',
        null, null, vector (coll, _n, _c));
      backup_note := concat (backup_note, case when backup_note = '' then '' else ', ' end, _n);
    }
    if (backup_note = '') backup_note := 'nothing to back up';

    deploy_result := DB.DBA.WEBLOG_DAV_DEPLOY_SKINNED (coll, route, vals[0], vals[1], skin, dav_user,
      case when admin_coll = '' then null else admin_coll end, admin_host, null,
      vals[2], vals[3], allow_template_overwrite, vals[4], vals[5]);
  }

  return concat ('{"dry_run":', case when dry_run = 0 then 'false' else 'true' end,
    ',"dav_collection":', DB.DBA.WEBLOG_UPGRADE_JSON_STR (coll),
    ',"collection":', DB.DBA.WEBLOG_UPGRADE_JSON_STR (coll_note),
    ',"public_route":', DB.DBA.WEBLOG_UPGRADE_JSON_STR (route),
    case when recorded_route <> '' and recorded_route <> route
      then concat (',"note":', DB.DBA.WEBLOG_UPGRADE_JSON_STR (sprintf ('route changes from the recorded %s', recorded_route))) else '' end,
    ',"host":', DB.DBA.WEBLOG_UPGRADE_JSON_STR (host),
    ',"current_index_vsp":', DB.DBA.WEBLOG_UPGRADE_JSON_STR (case is_template when 'yes' then 'this template' when 'no' then 'hand-built (replaced only with allow_template_overwrite)' else 'none' end),
    ',"title":', DB.DBA.WEBLOG_UPGRADE_JSON_STR (vals[0]), ',"title_from":', DB.DBA.WEBLOG_UPGRADE_JSON_STR (srcs[0]),
    ',"tagline":', DB.DBA.WEBLOG_UPGRADE_JSON_STR (vals[1]), ',"tagline_from":', DB.DBA.WEBLOG_UPGRADE_JSON_STR (srcs[1]),
    ',"tagline_link":', DB.DBA.WEBLOG_UPGRADE_JSON_STR (vals[2]), ',"tagline_link_text":', DB.DBA.WEBLOG_UPGRADE_JSON_STR (vals[3]),
    ',"tagline_help":', DB.DBA.WEBLOG_UPGRADE_JSON_STR (case when vals[4] is null then null else concat (vals[4], ' = ', vals[5]) end),
    ',"skin":', DB.DBA.WEBLOG_UPGRADE_JSON_STR (skin),
    ',"admin_user":', DB.DBA.WEBLOG_UPGRADE_JSON_STR (dav_user),
    ',"admin_collection":', DB.DBA.WEBLOG_UPGRADE_JSON_STR (case when admin_coll = '' then '(deploy default)' else admin_coll end),
    ',"admin_host":', DB.DBA.WEBLOG_UPGRADE_JSON_STR (admin_host),
    case when dry_run = 0 then concat (',"backup":', DB.DBA.WEBLOG_UPGRADE_JSON_STR (backup_note), ',"deploy":', deploy_result) else '' end,
    '}');
}
;


-- Usage: deploy against an arbitrary local collection.
-- SELECT DB.DBA.WEBLOG_DAV_DEPLOY_SKINNED ('/DAV/home/dba/weblog-test/', '/weblog-test/', 'My Test Weblog', 'A configurable, skinnable weblog view of a WebDAV folder.', 'classic', 'dba');
--
-- Switch the live skin without redeploying (per-request override also works via ?skin=editorial):
-- SELECT DB.DBA.DAV_PROP_SET ('/DAV/home/dba/weblog-test/', 'weblog:skin', 'editorial', 'dba', (SELECT pwd_magic_calc (U_NAME, U_PASSWORD, 1) FROM DB.DBA.SYS_USERS WHERE U_NAME = 'dba'), 1);
--
-- Turn on the newsletter footer band:
-- SELECT DB.DBA.DAV_PROP_SET ('/DAV/home/dba/weblog-test/', 'weblog:newsletterEnabled', 'true', 'dba', (SELECT pwd_magic_calc (U_NAME, U_PASSWORD, 1) FROM DB.DBA.SYS_USERS WHERE U_NAME = 'dba'), 1);

-- Verification
SELECT HP_LISTEN_HOST, HP_HOST, HP_LPATH, HP_PPATH, HP_RUN_VSP_AS, HP_OPTIONS FROM DB.DBA.HTTP_PATH WHERE HP_PPATH LIKE '%weblog-test%';
