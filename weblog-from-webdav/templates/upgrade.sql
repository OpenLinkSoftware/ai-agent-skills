-- ============================================================================
-- upgrade.sql -- THE single file for a fresh install AND every upgrade of a
-- weblog-from-webdav
-- deployment (templates/deploy-weblog-skinned.sql), for manual application
-- via your own working isql session.
--
-- WHAT THIS IS
--   A concatenation, as of the date below, of:
--     1. templates/register-weblog-newsletter.sql
--     2. templates/deploy-weblog-skinned.sql
--   plus automatic pre-flight backups and one final call to (re)deploy the
--   target collection index.vsp and admin dashboard. Both source files
--   are idempotent installers (each DROPs then recreates its own
--   procedures). Running this file end to end is equivalent to reinstalling
--   both templates by hand and then (re)deploying -- and covers a FIRST-EVER
--   deploy just as well as an upgrade of an existing one, and there is no
--   separate "initial setup" script.
--
-- WHEN TO REGENERATE INSTEAD OF REUSING THIS COPY
--   This file is a SNAPSHOT, not a maintained source of truth. If
--   templates/register-weblog-newsletter.sql or templates/deploy-weblog-skinned.sql
--   change after the date below, regenerate this file rather than trusting
--   a stale copy.
--
-- AUTOMATIC PRE-FLIGHT BACKUPS (added 2026-09-23 -- the comments on each
-- backup block below give the exact restore steps)
--   1. Before Section 1 DROPs and recreates WEBLOG_SUBSCRIBER, its current
--      contents (if any) are copied into a fresh, timestamped
--      WEBLOG_SUBSCRIBER_BACKUP_<timestamp> table -- never overwritten by a
--      later run.
--   2. Before the UPGRADE step overwrites index.vsp/dashboard.html, their
--      current content (if any) is copied into DB.DBA.WEBLOG_UPGRADE_BACKUP
--      (created on first use, never dropped by a reinstall).
--   These make "can I revert if this fails" true by default -- but they
--   only cover what THIS file changes. They are not a substitute for your
--   own backup of anything else on the target instance.
--
-- HOW TO RUN
--   1. Set the TARGET just below: DAV collection, public host, public path.
--   2. isql <host>:<port> <user> <password> upgrade.sql
--      (plain SQL login, or WebID-TLS with -X <cert.p12> -T <CA bundle> --
--       whatever already works for isql against this target, as dba)
--   The last statement prints a JSON report: every value used and where it
--   came from (recorded / current index.vsp / default), the backup taken,
--   and the deploy result. Set dry_run to 1 first to see the plan only.
--
-- Generated from weblog-from-webdav templates as of 2026-09-27.
-- ============================================================================

-- ============================================================================
-- TARGET -- the only thing to edit, for a FRESH INSTALL or an UPGRADE.
-- Three values are required:
--   1. the weblog DAV collection
--   2. the host of its public URL
--   3. the path of its public URL
-- Everything else (title, tagline, admin user and dashboard location, skin,
-- newsletter settings ...) is looked up: from what earlier deploys recorded
-- on the collection, or, the first time, from its current index.vsp. See
-- DB.DBA.WEBLOG_UPGRADE in Section 2.
--
-- The public URL is given as host + path rather than one literal URL:
-- a literal like https://host/path in a file isql loads can trigger the isql
-- macro substitution.
--
-- allow_template_overwrite: set to 1 ONLY to replace an index.vsp this
-- template did not generate (a hand-built site such as the one
-- deploy-weblog-opl-site-facet.sql produced). It is backed up first.
-- dry_run: set to 1 to print the resolved plan and change nothing -- the
-- procedures are still (re)installed.
-- admin_collection: '' to keep the recorded location (or the default on a
-- first deploy), or a /DAV/... path to choose where the admin dashboard lives.
--
-- Examples:
--   '/DAV/demos/daas/',                    'linkeddata.uriburner.com', '/weblog/'
--   '/DAV/www2.openlinksw.com/data/html/', 'www.openlinksw.com',       '/weblog/'
-- ============================================================================
-- Keep every comment above this point free of semicolons and apostrophes:
-- otherwise Conductor Interactive SQL can misread where this statement starts
-- and skip it without an error, and the run ends in SR185 Undefined
-- procedure TMP_WEBLOG_UPGRADE_TARGET (www.openlinksw.com, 2026-12-10).
create procedure DB.DBA.TMP_WEBLOG_UPGRADE_TARGET ()
{
  return vector (
    -- Required: where the weblog lives and where it is served.
    '',       -- DAV collection, e.g. '/DAV/demos/daas/'  (created if missing)
    '',       -- public host,    e.g. 'linkeddata.uriburner.com'
    '',       -- public path,    e.g. '/weblog/'
    0,        -- allow_template_overwrite (1 only to replace a hand-built index.vsp)
    0,        -- dry_run (1 = print the plan, change nothing)
    '',       -- admin_collection ('' = recorded / default)
    -- Optional masthead -- fill in for a FRESH INSTALL, or to change it.
    -- Blank = keep what the weblog has (recorded, or read from its page),
    -- a brand-new weblog with these blank gets "WebDAV Weblog" and a
    -- generic tagline.
    '',       -- title,             e.g. 'OpenLink Software Weblog'
    '',       -- tagline
    '',       -- tagline link URL,  e.g. the DAV collection path
    '',       -- tagline link text, e.g. 'WebDAV Folder'
    '',       -- help-tooltip term, e.g. 'Data Spaces'
    '');      -- help-tooltip text
}
;

-- ============================================================================
-- PRE-FLIGHT BACKUP 1 of 2 -- WEBLOG_SUBSCRIBER, before Section 1 drops and
-- recreates it. Runs automatically, every time this file is run. Best-effort
-- (a missing table on a first-ever install is not an error -- there is
-- nothing to back up yet).
--
-- Each run creates its OWN timestamped table, e.g.
-- WEBLOG_SUBSCRIBER_BACKUP_20260923_143012 -- never overwritten by a later
-- run, so every prior upgrade's subscriber snapshot stays available.
--
-- TO RESTORE from a backup table (only if Section 1 below actually ran and
-- lost data you need back -- check first, most reinstalls need no restore):
--   insert into DB.DBA.WEBLOG_SUBSCRIBER
--     (WS_DAV_COLLECTION, WS_EMAIL, WS_NAME, WS_COUNTRY, WS_STATUS, WS_TOKEN,
--      WS_SUBSCRIBED_AT, WS_CONFIRMED_AT, WS_LAST_SENT_AT)
--   select WS_DAV_COLLECTION, WS_EMAIL, WS_NAME, WS_COUNTRY, WS_STATUS, WS_TOKEN,
--          WS_SUBSCRIBED_AT, WS_CONFIRMED_AT, WS_LAST_SENT_AT
--   from DB.DBA.WEBLOG_SUBSCRIBER_BACKUP_<timestamp-of-the-run-you-want>;
-- (the unique index on (WS_DAV_COLLECTION, WS_EMAIL) means a restore after
-- new signups already landed will skip/conflict on overlapping rows -- check
-- for conflicts first if the table is not empty.)
-- ============================================================================

create procedure DB.DBA.TMP_WEBLOG_UPGRADE_BACKUP_SUBSCRIBERS ()
{
  declare ts, backup_table_name varchar;
  declare dot_pos int;
  declare exit handler for sqlstate '*' { return 'Pre-flight subscriber backup skipped (no existing WEBLOG_SUBSCRIBER table to back up -- fine on a first-ever install).'; };
  if ((select count (*) from SYS_COLS where "TABLE" = 'DB.DBA.WEBLOG_SUBSCRIBER') = 0)
    return 'No existing WEBLOG_SUBSCRIBER table -- nothing to back up (first-ever install).';
  ts := replace (replace (replace (cast (now () as varchar), '-', ''), ':', ''), ' ', '_');
  dot_pos := strchr (ts, '.');
  if (dot_pos is not null) ts := subseq (ts, 0, dot_pos);
  backup_table_name := sprintf ('DB.DBA.WEBLOG_SUBSCRIBER_BACKUP_%s', ts);
  -- CREATE TABLE ... AS SELECT copies STRUCTURE ONLY in this Virtuoso build
  -- (verified live 2026-09-23) -- the data must be copied with a separate
  -- INSERT ... SELECT, never assume CTAS alone backs up rows.
  exec (sprintf ('create table %s as select * from DB.DBA.WEBLOG_SUBSCRIBER', backup_table_name));
  exec (sprintf ('insert into %s select * from DB.DBA.WEBLOG_SUBSCRIBER', backup_table_name));
  return sprintf ('Backed up WEBLOG_SUBSCRIBER to %s before reinstalling.', backup_table_name);
}
;
select DB.DBA.TMP_WEBLOG_UPGRADE_BACKUP_SUBSCRIBERS ();
drop procedure DB.DBA.TMP_WEBLOG_UPGRADE_BACKUP_SUBSCRIBERS;


-- ============================================================================
-- SECTION 1 of 2: templates/register-weblog-newsletter.sql
-- ============================================================================

-- Register the double-opt-in, batch-digest newsletter feature for a
-- weblog-from-webdav collection deployed by deploy-weblog-skinned.sql.
-- Run as: isql 1111 dba <password> register-weblog-newsletter.sql
--
-- Requires deploy-weblog-skinned.sql to already be installed (it defines
-- DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP, the shared collection-level config
-- property reader both index.vsp and the procedures below use).
--
-- Mail is sent through the operator's own SMTP relay: weblog:newsletterSmtpServer
-- if set on the collection, else the same relay DB.DBA.WA_SEND_MAIL already
-- uses (WA_SETTINGS.WS_SMTP, or virtuoso.ini [HTTPServer] DefaultMailServer
-- when WA_SETTINGS.WS_USE_DEFAULT_SMTP=1) -- no external ESP involved.
--
-- Config properties (set with DB.DBA.DAV_PROP_SET on the collection path):
--   weblog:newsletterEnabled           'true' | 'false' (default false; read by index.vsp)
--   weblog:newsletterFromAddress       e.g. 'news@example.org'
--   weblog:newsletterFromName          e.g. 'My Weblog'
--   weblog:newsletterConfirmBaseUrl    absolute scheme+host, e.g. 'http://localhost:8890'
--                                      (index.vsp's ?nl_action=subscribe handler
--                                      derives this from the request when possible;
--                                      this is the fallback, used by the digest
--                                      scheduler which has no request context)
--   weblog:newsletterDigestIntervalMinutes  integer minutes (default 10080 = weekly)
--   weblog:newsletterMirrorRdf         'true' | 'false' (default true)
--   weblog:newsletterSmtpServer        optional SMTP relay override
--   weblog:newsletterContentMode       'auto' (default) | 'snippet' | 'full' --
--                                      what goes in the email body per post.
--                                      'auto' sends a short lede/tagline
--                                      snippet for this skill's own detected
--                                      interactive infographics (floating
--                                      nav present) and the full post body
--                                      for a plain prose post -- mirrors how
--                                      Substack sends full content inline
--                                      for an ordinary post but falls back
--                                      to "read in app" for anything more
--                                      elaborate. 'snippet' or 'full' forces
--                                      that choice for every post. See
--                                      WEBLOG_NEWSLETTER_POST_EXCERPT.
--
-- weblog:publicRoute is set automatically by deploy-weblog-skinned.sql --
-- it is how these procedures build web-facing confirm/unsubscribe links
-- that point at the public route rather than the internal DAV collection
-- path, which need not match.

CREATE PROCEDURE DB.DBA.TMP_WEBLOG_NEWSLETTER_DROP ()
{
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; }; exec ('DROP PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_UNSCHEDULE_DIGEST'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; }; exec ('DROP PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_SCHEDULE_DIGEST'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; }; exec ('DROP PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_SEND_DIGEST'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; }; exec ('DROP PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_HTML_SHELL'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; }; exec ('DROP PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_POST_CARD'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; }; exec ('DROP PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_POST_EXCERPT'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; }; exec ('DROP PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_IS_INFOGRAPHIC'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; }; exec ('DROP PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_FIND_TAGGED_TEXT'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; }; exec ('DROP PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_EXTRACT_STYLE_BLOCKS'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; }; exec ('DROP PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_STRIP_ELEMENT'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; }; exec ('DROP PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_STRIP_BLOCK'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; }; exec ('DROP PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_POST_TITLE'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; }; exec ('DROP PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_MIRROR_RDF'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; }; exec ('DROP PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_IMPORT_RDF'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; }; exec ('DROP PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_IMPORT_CSV'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; }; exec ('DROP PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_IMPORT_ONE'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; }; exec ('DROP PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_SEND_ACTIVATION'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; }; exec ('DROP PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_SEND_UNSUBSCRIBE_NOTICE'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; }; exec ('DROP PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_UNSUBSCRIBE'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; }; exec ('DROP PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_CONFIRM'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; }; exec ('DROP PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_SUBSCRIBE'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; }; exec ('DROP PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_NOTIFY_ADMIN'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; }; exec ('DROP PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_BULK_HEADERS'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; }; exec ('DROP PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_RESOLVE_SMTP'); }
  { DECLARE EXIT HANDLER FOR SQLSTATE '*' { ; }; exec ('DROP TABLE DB.DBA.WEBLOG_SUBSCRIBER'); }
}
;
DB.DBA.TMP_WEBLOG_NEWSLETTER_DROP ();
DROP PROCEDURE DB.DBA.TMP_WEBLOG_NEWSLETTER_DROP;

CREATE TABLE DB.DBA.WEBLOG_SUBSCRIBER
(
  WS_ID INTEGER IDENTITY,
  WS_DAV_COLLECTION VARCHAR,
  WS_EMAIL VARCHAR,
  WS_NAME VARCHAR,
  WS_COUNTRY VARCHAR,
  WS_STATUS VARCHAR,
  WS_TOKEN VARCHAR,
  WS_SUBSCRIBED_AT DATETIME,
  WS_CONFIRMED_AT DATETIME,
  WS_LAST_SENT_AT DATETIME,
  PRIMARY KEY (WS_ID)
)
;

CREATE UNIQUE INDEX WEBLOG_SUBSCRIBER_UQ ON DB.DBA.WEBLOG_SUBSCRIBER (WS_DAV_COLLECTION, WS_EMAIL);
-- One row per confirmation email the subscribe form sends: when, for which
-- weblog, and a salted hash of who asked (never the address itself). It lets
-- WEBLOG_NEWSLETTER_SUBSCRIBE limit how many a visitor, a weblog or a day may
-- trigger. Rows older than two days are purged. Created here, and kept across
-- upgrades (only WEBLOG_SUBSCRIBER is recreated by them).
CREATE PROCEDURE DB.DBA.TMP_WEBLOG_SUBSCRIBE_LOG_TABLE ()
{
  declare exit handler for sqlstate '*' { return 0; };
  exec ('CREATE TABLE DB.DBA.WEBLOG_SUBSCRIBE_LOG (WSL_ID INTEGER IDENTITY, WSL_AT DATETIME, WSL_COLL VARCHAR, WSL_SRC VARCHAR, PRIMARY KEY (WSL_ID))');
  return 1;
}
;
DB.DBA.TMP_WEBLOG_SUBSCRIBE_LOG_TABLE ();
DROP PROCEDURE DB.DBA.TMP_WEBLOG_SUBSCRIBE_LOG_TABLE;
commit work;
-- Commit before the procedures below compile against the table: a client
-- that runs the whole script as one transaction (Conductor's Interactive
-- SQL) otherwise leaves it invisible to them -- "SQ200: No table
-- DB.DBA.WEBLOG_SUBSCRIBER", seen live 2026-09-27. Harmless under isql.
commit work;

-- Resolve the SMTP relay the same way DB.DBA.WA_SEND_MAIL does, honoring a
-- per-collection override first.
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_RESOLVE_SMTP (IN dav_collection VARCHAR)
{
  declare smtp_server VARCHAR;
  smtp_server := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (dav_collection, 'weblog:newsletterSmtpServer', '');
  if (smtp_server is not null and trim (smtp_server) <> '')
    return trim (smtp_server);
  -- WA_SETTINGS exists only where the ODS / WA packages are installed, so it is
  -- read through exec (): a server without it falls back to the ini setting.
  declare st, msg, meta, rows any;
  st := '00000';
  rows := null;
  exec ('select max (WS_USE_DEFAULT_SMTP), max (WS_SMTP) from DB.DBA.WA_SETTINGS', st, msg, vector (), 10, meta, rows);
  if (st = '00000' and rows is not null and length (rows) > 0 and rows[0][1] is not null and coalesce (rows[0][0], 0) <> 1)
    return rows[0][1];
  return cfg_item_value (virtuoso_ini_path (), 'HTTPServer', 'DefaultMailServer');
}
;

-- Shared template renderer for every editable outbound-email subject/body.
-- Reads a weblog:* property (falling back to default_text when unset --
-- every email keeps working exactly as before until an admin explicitly
-- customizes it), then substitutes each {{TOKEN}} in replacements
-- (a flat vector: token, value, token, value, ...) via plain string
-- replace(). No markdown/HTML interpretation -- a template used in a
-- text/plain body stays plain text, one used in an HTML body can contain
-- real HTML exactly as the surrounding code already does.
CREATE PROCEDURE DB.DBA.WEBLOG_RENDER_EMAIL_TEMPLATE (IN dav_collection VARCHAR, IN prop_name VARCHAR, IN default_text VARCHAR, IN replacements ANY)
{
  declare coll, text_out VARCHAR;
  declare i INTEGER;
  coll := trim (dav_collection);
  if (subseq (coll, length (coll) - 1) <> '/') coll := coll || '/';
  text_out := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, prop_name, default_text);
  if (text_out is null or text_out = '') text_out := default_text;
  for (i := 0; i < length (replacements); i := i + 2)
    text_out := replace (text_out, replacements[i], cast (replacements[i + 1] as varchar));
  return text_out;
}
;

-- Every template that references a placeholder marked required below must
-- actually contain it, or the resulting email would be missing something
-- essential (a confirm link with no link is not a confirmation email).
-- Returns '' when valid, else a message naming the missing token(s) --
-- checked before ANY weblog:emailSubject*/emailBody* property is written.
CREATE PROCEDURE DB.DBA.WEBLOG_CHECK_EMAIL_TEMPLATE_TOKENS (IN text_in VARCHAR, IN required_tokens ANY)
{
  declare i INTEGER;
  declare missing VARCHAR;
  missing := '';
  for (i := 0; i < length (required_tokens); i := i + 1)
    if (strstr (text_in, required_tokens[i]) is null)
      missing := missing || required_tokens[i] || ' ';
  if (missing = '') return '';
  return sprintf ('missing required placeholder(s): %s', trim (missing));
}
;

-- Shared bulk-mail headers (Message-ID, List-Id, Precedence, and -- when a
-- per-recipient unsubscribe link is available -- List-Unsubscribe /
-- List-Unsubscribe-Post) for every outbound newsletter message. Returns an
-- \r\n-terminated header block ready to splice between the existing
-- Date/Subject/Content-Type headers and the blank line that starts the body.
-- These headers reduce spam-tagging risk (missing Message-ID is itself a
-- negative signal; List-Unsubscribe/-Post is what lets Gmail/Yahoo/Outlook
-- show a native one-click Unsubscribe control) but do NOT substitute for
-- SPF/DKIM/DMARC alignment on the sending domain and relay, which this VSP
-- code has no way to configure -- see SKILL.md.
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_BULK_HEADERS (IN dav_collection VARCHAR, IN from_addr VARCHAR, IN from_name VARCHAR, IN recipient_email VARCHAR, IN unsub_url VARCHAR := null)
{
  declare coll, domain, list_slug, list_id, msg_id, hdrs, admin_email VARCHAR;
  declare at_pos, i INTEGER;

  coll := trim (dav_collection);
  if (subseq (coll, length (coll) - 1) <> '/') coll := coll || '/';

  domain := 'localhost';
  at_pos := strchr (coalesce (from_addr, ''), '@');
  if (at_pos is not null and at_pos >= 0 and at_pos < length (from_addr) - 1)
    domain := trim (subseq (from_addr, at_pos + 1, length (from_addr)));
  if (domain = '') domain := 'localhost';

  -- List-Id (RFC 2919) identifies the list itself, not the message -- one
  -- stable slug per collection, sanitized to lowercase alnum + '-' since the
  -- public route is a URL path, not a valid header-safe token as-is.
  list_slug := lower (trim (DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:publicRoute', coll)));
  {
    declare out_s, ch VARCHAR;
    out_s := '';
    for (i := 0; i < length (list_slug); i := i + 1)
    {
      ch := subseq (list_slug, i, i + 1);
      if ((ch >= 'a' and ch <= 'z') or (ch >= '0' and ch <= '9'))
        out_s := out_s || ch;
      else if (out_s <> '' and subseq (out_s, length (out_s) - 1, length (out_s)) <> '-')
        out_s := out_s || '-';
    }
    while (length (out_s) > 0 and subseq (out_s, length (out_s) - 1, length (out_s)) = '-')
      out_s := subseq (out_s, 0, length (out_s) - 1);
    if (out_s = '') out_s := 'weblog';
    list_slug := out_s;
  }
  list_id := sprintf ('%s <%s.%s>', coalesce (from_name, 'Weblog Newsletter'), list_slug, domain);

  msg_id := sprintf ('<%s@%s>', md5 (concat (coalesce (recipient_email, ''), cast (now () as varchar), cast (rnd (1000000000) as varchar), cast (rnd (1000000000) as varchar))), domain);

  hdrs := sprintf ('Message-ID: %s\r\nList-Id: %s\r\nPrecedence: bulk\r\nAuto-Submitted: auto-generated\r\n', msg_id, list_id);
  -- The From header is stated here, not left for smtp_send to fill in from the
  -- envelope sender: the two differ when weblog:newsletterBounceAddress is set.
  hdrs := concat (sprintf ('From: %s <%s>\r\n', DB.DBA.WEBLOG_MIME_HEADER_TEXT (coalesce (from_name, 'Weblog Newsletter')), from_addr), hdrs);
  if (unsub_url is not null and trim (unsub_url) <> '')
    hdrs := hdrs || sprintf ('List-Unsubscribe: <%s>\r\nList-Unsubscribe-Post: List-Unsubscribe=One-Click\r\n', trim (unsub_url));

  -- Reply-To the operator's own address (weblog:adminEmail) rather than the
  -- From address -- From often stays a stable noreply-style identity for
  -- SPF/DKIM alignment, while replies should land somewhere a human reads.
  admin_email := trim (DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:adminEmail', ''));
  if (admin_email <> '')
    hdrs := hdrs || sprintf ('Reply-To: %s\r\n', admin_email);

  return hdrs;
}
;

-- Operational alert to the site operator (weblog:adminEmail) -- NOT
-- subscriber-facing mail, so no bulk-mail headers here. Silent no-op
-- (returns 0) if no admin email or no mail server is configured, matching
-- this file's soft-fail-on-missing-config convention throughout.
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_NOTIFY_ADMIN (IN dav_collection VARCHAR, IN subject_suffix VARCHAR, IN body_text VARCHAR)
{
  declare coll, admin_email, from_addr, from_name, smtp_server, subj, msg VARCHAR;
  declare exit handler for sqlstate '*' { return 0; };

  coll := trim (dav_collection);
  if (subseq (coll, length (coll) - 1) <> '/') coll := coll || '/';

  admin_email := trim (DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:adminEmail', ''));
  if (admin_email = '') return 0;

  from_name := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterFromName', 'Weblog Newsletter');
  from_addr := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterFromAddress', 'noreply@localhost');

  smtp_server := DB.DBA.WEBLOG_NEWSLETTER_RESOLVE_SMTP (coll);
  if (smtp_server is null or trim (smtp_server) = '') return 0;

  subj := DB.DBA.WEBLOG_RENDER_EMAIL_TEMPLATE (coll, 'weblog:emailSubjectAdminAlert',
    '{{WEBLOG_TITLE}} admin: {{SUBJECT_SUFFIX}}', vector ('{{WEBLOG_TITLE}}', from_name, '{{SUBJECT_SUFFIX}}', subject_suffix));
  msg := sprintf ('Date: %s\r\nSubject: %s\r\nContent-Type: text/plain; charset=UTF-8\r\n\r\n%s\r\n', date_rfc1123 (now ()), subj, body_text);

  smtp_send (smtp_server, DB.DBA.WEBLOG_NEWSLETTER_ENVELOPE_FROM (coll, from_name, from_addr), admin_email, msg);
  return 1;
}
;

-- Best-effort dashboard refresh: subscribe/confirm/unsubscribe all change
-- what the admin dashboard shows, but happen from the PUBLIC route with no
-- admin present to trigger one -- unlike every admin_action, which already
-- refreshes the dashboard on its way back. Without this, a real confirmed
-- subscriber can sit invisible on a dashboard.html snapshot from whenever
-- it was last regenerated (confirmed live: a subscriber confirmed hours
-- earlier, with no scheduled auto-refresh configured, still showed as 0
-- subscribers on the dashboard). Never blocks the subscriber-facing action
-- itself if the refresh fails or the dashboard proc isn't installed.
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_TRY_DASHBOARD_REFRESH (IN dav_collection VARCHAR)
{
  declare exit handler for sqlstate '*' { ; };
  if ((select count (*) from DB.DBA.SYS_PROCEDURES where P_NAME = 'DB.DBA.WEBLOG_DASHBOARD_REFRESH') > 0)
    DB.DBA.WEBLOG_DASHBOARD_REFRESH (dav_collection);
}
;

-- ==========================================================================
-- Country list for the subscribe form and for normalizing stored/imported
-- countries. WS_COUNTRY holds an ISO 3166-1 alpha-2 code (the value
-- schema:addressCountry expects), never free text. Generated from the tz
-- database's iso3166.tab (249 entries), with a few names changed to
-- their more familiar form (GB, BQ, KP, KR, UM). Names are HTML-escaped and
-- ASCII-only (&#244; etc.), so they can be emitted with %s from any context
-- -- see WEBLOG_HTML_ESC_BYTES for why %V is avoided for non-ASCII here.
-- ==========================================================================

-- vector (code, name_html, code, name_html, ...), sorted by name.
CREATE PROCEDURE DB.DBA.WEBLOG_COUNTRY_LIST ()
{
  return vector (
    'AF', 'Afghanistan',
    'AX', '&#197;land Islands',
    'AL', 'Albania',
    'DZ', 'Algeria',
    'AD', 'Andorra',
    'AO', 'Angola',
    'AI', 'Anguilla',
    'AQ', 'Antarctica',
    'AG', 'Antigua &amp; Barbuda',
    'AR', 'Argentina',
    'AM', 'Armenia',
    'AW', 'Aruba',
    'AU', 'Australia',
    'AT', 'Austria',
    'AZ', 'Azerbaijan',
    'BS', 'Bahamas',
    'BH', 'Bahrain',
    'BD', 'Bangladesh',
    'BB', 'Barbados',
    'BY', 'Belarus',
    'BE', 'Belgium',
    'BZ', 'Belize',
    'BJ', 'Benin',
    'BM', 'Bermuda',
    'BT', 'Bhutan',
    'BO', 'Bolivia',
    'BA', 'Bosnia &amp; Herzegovina',
    'BW', 'Botswana',
    'BV', 'Bouvet Island',
    'BR', 'Brazil',
    'IO', 'British Indian Ocean Territory',
    'BN', 'Brunei',
    'BG', 'Bulgaria',
    'BF', 'Burkina Faso',
    'BI', 'Burundi',
    'KH', 'Cambodia',
    'CM', 'Cameroon',
    'CA', 'Canada',
    'CV', 'Cape Verde',
    'BQ', 'Caribbean Netherlands',
    'KY', 'Cayman Islands',
    'CF', 'Central African Rep.',
    'TD', 'Chad',
    'CL', 'Chile',
    'CN', 'China',
    'CX', 'Christmas Island',
    'CC', 'Cocos (Keeling) Islands',
    'CO', 'Colombia',
    'KM', 'Comoros',
    'CD', 'Congo (Dem. Rep.)',
    'CG', 'Congo (Rep.)',
    'CK', 'Cook Islands',
    'CR', 'Costa Rica',
    'CI', 'C&#244;te d&#8217;Ivoire',
    'HR', 'Croatia',
    'CU', 'Cuba',
    'CW', 'Cura&#231;ao',
    'CY', 'Cyprus',
    'CZ', 'Czech Republic',
    'DK', 'Denmark',
    'DJ', 'Djibouti',
    'DM', 'Dominica',
    'DO', 'Dominican Republic',
    'TL', 'East Timor',
    'EC', 'Ecuador',
    'EG', 'Egypt',
    'SV', 'El Salvador',
    'GQ', 'Equatorial Guinea',
    'ER', 'Eritrea',
    'EE', 'Estonia',
    'SZ', 'Eswatini (Swaziland)',
    'ET', 'Ethiopia',
    'FK', 'Falkland Islands',
    'FO', 'Faroe Islands',
    'FJ', 'Fiji',
    'FI', 'Finland',
    'FR', 'France',
    'GF', 'French Guiana',
    'PF', 'French Polynesia',
    'TF', 'French S. Terr.',
    'GA', 'Gabon',
    'GM', 'Gambia',
    'GE', 'Georgia',
    'DE', 'Germany',
    'GH', 'Ghana',
    'GI', 'Gibraltar',
    'GR', 'Greece',
    'GL', 'Greenland',
    'GD', 'Grenada',
    'GP', 'Guadeloupe',
    'GU', 'Guam',
    'GT', 'Guatemala',
    'GG', 'Guernsey',
    'GN', 'Guinea',
    'GW', 'Guinea-Bissau',
    'GY', 'Guyana',
    'HT', 'Haiti',
    'HM', 'Heard Island &amp; McDonald Islands',
    'HN', 'Honduras',
    'HK', 'Hong Kong',
    'HU', 'Hungary',
    'IS', 'Iceland',
    'IN', 'India',
    'ID', 'Indonesia',
    'IR', 'Iran',
    'IQ', 'Iraq',
    'IE', 'Ireland',
    'IM', 'Isle of Man',
    'IL', 'Israel',
    'IT', 'Italy',
    'JM', 'Jamaica',
    'JP', 'Japan',
    'JE', 'Jersey',
    'JO', 'Jordan',
    'KZ', 'Kazakhstan',
    'KE', 'Kenya',
    'KI', 'Kiribati',
    'KW', 'Kuwait',
    'KG', 'Kyrgyzstan',
    'LA', 'Laos',
    'LV', 'Latvia',
    'LB', 'Lebanon',
    'LS', 'Lesotho',
    'LR', 'Liberia',
    'LY', 'Libya',
    'LI', 'Liechtenstein',
    'LT', 'Lithuania',
    'LU', 'Luxembourg',
    'MO', 'Macau',
    'MG', 'Madagascar',
    'MW', 'Malawi',
    'MY', 'Malaysia',
    'MV', 'Maldives',
    'ML', 'Mali',
    'MT', 'Malta',
    'MH', 'Marshall Islands',
    'MQ', 'Martinique',
    'MR', 'Mauritania',
    'MU', 'Mauritius',
    'YT', 'Mayotte',
    'MX', 'Mexico',
    'FM', 'Micronesia',
    'MD', 'Moldova',
    'MC', 'Monaco',
    'MN', 'Mongolia',
    'ME', 'Montenegro',
    'MS', 'Montserrat',
    'MA', 'Morocco',
    'MZ', 'Mozambique',
    'MM', 'Myanmar (Burma)',
    'NA', 'Namibia',
    'NR', 'Nauru',
    'NP', 'Nepal',
    'NL', 'Netherlands',
    'NC', 'New Caledonia',
    'NZ', 'New Zealand',
    'NI', 'Nicaragua',
    'NE', 'Niger',
    'NG', 'Nigeria',
    'NU', 'Niue',
    'NF', 'Norfolk Island',
    'KP', 'North Korea',
    'MK', 'North Macedonia',
    'MP', 'Northern Mariana Islands',
    'NO', 'Norway',
    'OM', 'Oman',
    'PK', 'Pakistan',
    'PW', 'Palau',
    'PS', 'Palestine',
    'PA', 'Panama',
    'PG', 'Papua New Guinea',
    'PY', 'Paraguay',
    'PE', 'Peru',
    'PH', 'Philippines',
    'PN', 'Pitcairn',
    'PL', 'Poland',
    'PT', 'Portugal',
    'PR', 'Puerto Rico',
    'QA', 'Qatar',
    'RE', 'R&#233;union',
    'RO', 'Romania',
    'RU', 'Russia',
    'RW', 'Rwanda',
    'AS', 'Samoa (American)',
    'WS', 'Samoa (western)',
    'SM', 'San Marino',
    'ST', 'Sao Tome &amp; Principe',
    'SA', 'Saudi Arabia',
    'SN', 'Senegal',
    'RS', 'Serbia',
    'SC', 'Seychelles',
    'SL', 'Sierra Leone',
    'SG', 'Singapore',
    'SK', 'Slovakia',
    'SI', 'Slovenia',
    'SB', 'Solomon Islands',
    'SO', 'Somalia',
    'ZA', 'South Africa',
    'GS', 'South Georgia &amp; the South Sandwich Islands',
    'KR', 'South Korea',
    'SS', 'South Sudan',
    'ES', 'Spain',
    'LK', 'Sri Lanka',
    'BL', 'St Barthelemy',
    'SH', 'St Helena',
    'KN', 'St Kitts &amp; Nevis',
    'LC', 'St Lucia',
    'SX', 'St Maarten (Dutch)',
    'MF', 'St Martin (French)',
    'PM', 'St Pierre &amp; Miquelon',
    'VC', 'St Vincent',
    'SD', 'Sudan',
    'SR', 'Suriname',
    'SJ', 'Svalbard &amp; Jan Mayen',
    'SE', 'Sweden',
    'CH', 'Switzerland',
    'SY', 'Syria',
    'TW', 'Taiwan',
    'TJ', 'Tajikistan',
    'TZ', 'Tanzania',
    'TH', 'Thailand',
    'TG', 'Togo',
    'TK', 'Tokelau',
    'TO', 'Tonga',
    'TT', 'Trinidad &amp; Tobago',
    'TN', 'Tunisia',
    'TR', 'Turkey',
    'TM', 'Turkmenistan',
    'TC', 'Turks &amp; Caicos Is',
    'TV', 'Tuvalu',
    'UM', 'U.S. Minor Outlying Islands',
    'UG', 'Uganda',
    'UA', 'Ukraine',
    'AE', 'United Arab Emirates',
    'GB', 'United Kingdom',
    'US', 'United States',
    'UY', 'Uruguay',
    'UZ', 'Uzbekistan',
    'VU', 'Vanuatu',
    'VA', 'Vatican City',
    'VE', 'Venezuela',
    'VN', 'Vietnam',
    'VG', 'Virgin Islands (UK)',
    'VI', 'Virgin Islands (US)',
    'WF', 'Wallis &amp; Futuna',
    'EH', 'Western Sahara',
    'YE', 'Yemen',
    'ZM', 'Zambia',
    'ZW', 'Zimbabwe');
}
;

-- Display name (HTML-escaped) for a code, or null if it isn't one.
CREATE PROCEDURE DB.DBA.WEBLOG_COUNTRY_NAME_HTML (IN code ANY)
{
  declare cl any;
  declare i int;
  if (code is null or not isstring (code) or length (code) <> 2) return null;
  code := upper (code);
  cl := DB.DBA.WEBLOG_COUNTRY_LIST ();
  for (i := 0; i < length (cl); i := i + 2)
    if (cl[i] = code) return cl[i + 1];
  return null;
}
;

-- Map a submitted or imported country value to its ISO code: accepts the
-- code itself (any case), the listed name, or a common alternative
-- ("UK", "USA", "Ivory Coast", accent-free spellings, ...). Returns null
-- for blank or unrecognized input, so free text is never stored.
CREATE PROCEDURE DB.DBA.WEBLOG_COUNTRY_NORMALIZE (IN val ANY)
{
  declare cl, aliases any;
  declare lkey VARCHAR;
  declare i int;
  if (val is null) return null;
  if (iswidestring (val)) val := charset_recode (val, '_WIDE_', 'UTF-8');
  if (not isstring (val)) return null;
  -- Typographic and straight apostrophes compare equal ("Cote d'Ivoire").
  lkey := replace (lower (trim (val)), concat (chr (226), chr (128), chr (153)), chr (39));
  if (lkey = '') return null;
  cl := DB.DBA.WEBLOG_COUNTRY_LIST ();
  -- Codes first: the cheap, common case (every value once normalized).
  if (length (lkey) = 2)
    for (i := 0; i < length (cl); i := i + 2)
      if (lower (cl[i]) = lkey) return cl[i];
  for (i := 0; i < length (cl); i := i + 2)
    if (replace (lower (DB.DBA.WEBLOG_HTML_UNESCAPE (cl[i + 1])), concat (chr (226), chr (128), chr (153)), chr (39)) = lkey)
      return cl[i];
  aliases := vector (
    'aland islands', 'AX',
    'america', 'US',
    'antigua and barbuda', 'AG',
    'bosnia and herzegovina', 'BA',
    'britain', 'GB',
    'britain (uk)', 'GB',
    'burma', 'MM',
    'cabo verde', 'CV',
    'caribbean nl', 'BQ',
    'cote d''ivoire', 'CI',
    'curacao', 'CW',
    'czechia', 'CZ',
    'democratic republic of the congo', 'CD',
    'dprk', 'KP',
    'dr congo', 'CD',
    'drc', 'CD',
    'eire', 'IE',
    'england', 'GB',
    'great britain', 'GB',
    'heard island and mcdonald islands', 'HM',
    'holland', 'NL',
    'holy see', 'VA',
    'hong kong sar', 'HK',
    'ivory coast', 'CI',
    'korea', 'KR',
    'korea (north)', 'KP',
    'korea (south)', 'KR',
    'macao', 'MO',
    'macau sar', 'MO',
    'mainland china', 'CN',
    'northern ireland', 'GB',
    'palestinian territories', 'PS',
    'prc', 'CN',
    'republic of china', 'TW',
    'republic of ireland', 'IE',
    'republic of korea', 'KR',
    'republic of the congo', 'CG',
    'reunion', 'RE',
    'russian federation', 'RU',
    'saint barthelemy', 'BL',
    'saint helena', 'SH',
    'saint kitts & nevis', 'KN',
    'saint lucia', 'LC',
    'saint maarten (dutch)', 'SX',
    'saint martin (french)', 'MF',
    'saint pierre & miquelon', 'PM',
    'saint vincent', 'VC',
    'sao tome and principe', 'ST',
    'scotland', 'GB',
    'south georgia and the south sandwich islands', 'GS',
    'st kitts and nevis', 'KN',
    'st pierre and miquelon', 'PM',
    'svalbard and jan mayen', 'SJ',
    'swaziland', 'SZ',
    'the netherlands', 'NL',
    'timor-leste', 'TL',
    'trinidad and tobago', 'TT',
    'turkiye', 'TR',
    'turks and caicos is', 'TC',
    'u.k.', 'GB',
    'u.s.', 'US',
    'u.s.a.', 'US',
    'uae', 'AE',
    'uk', 'GB',
    'united states of america', 'US',
    'us minor outlying islands', 'UM',
    'usa', 'US',
    'viet nam', 'VN',
    'wales', 'GB',
    'wallis and futuna', 'WF');
  for (i := 0; i < length (aliases); i := i + 2)
    if (aliases[i] = lkey) return aliases[i + 1];
  return null;
}
;

-- One-time cleanup of free-text countries stored before the drop-down:
-- rewrites every value WEBLOG_COUNTRY_NORMALIZE recognizes to its code,
-- clears blanks, and leaves anything unrecognized untouched (the dashboard
-- shows it as-is) rather than discarding it. Idempotent.
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_NORMALIZE_COUNTRIES (IN dav_collection VARCHAR)
{
  declare coll, code VARCHAR;
  declare changed, unrecognized int;
  coll := trim (dav_collection);
  if (subseq (coll, length (coll) - 1) <> '/') coll := coll || '/';
  changed := 0;
  unrecognized := 0;
  for (select WS_ID as _id, WS_COUNTRY as _c from DB.DBA.WEBLOG_SUBSCRIBER
        where WS_DAV_COLLECTION = coll and WS_COUNTRY is not null) do
  {
    code := DB.DBA.WEBLOG_COUNTRY_NORMALIZE (_c);
    if (code is null)
    {
      if (trim (cast (_c as varchar)) = '')
      {
        update DB.DBA.WEBLOG_SUBSCRIBER set WS_COUNTRY = null where WS_ID = _id;
        changed := changed + 1;
      }
      else
        unrecognized := unrecognized + 1;
    }
    else if (code <> cast (_c as varchar))
    {
      update DB.DBA.WEBLOG_SUBSCRIBER set WS_COUNTRY = code where WS_ID = _id;
      changed := changed + 1;
    }
  }
  return sprintf ('{"changed":%d,"unrecognized":%d}', changed, unrecognized);
}
;

-- Strict check for an address typed into the public subscribe form. The form
-- is open to the whole internet and the value reaches the mail server and the
-- subscriber list, so anything outside plain addresses is refused: whitespace,
-- quotes, brackets, control characters (a CR/LF here is an SMTP command
-- injection), a second @, over-long values, and names that can never receive
-- mail (RFC 2606 / 6761 reserved: example.*, .test, .invalid, .localhost ...).
-- Returns 1 for acceptable, 0 otherwise.
CREATE PROCEDURE DB.DBA.WEBLOG_EMAIL_VALID (IN e VARCHAR)
{
  declare at_pos integer;
  declare lp, dom, tld, m varchar;
  if (e is null or not isstring (e)) return 0;
  if (length (e) < 6 or length (e) > 254) return 0;
  at_pos := strchr (e, '@');
  if (at_pos is null or at_pos < 1) return 0;
  if (strrchr (e, '@') <> at_pos) return 0;
  lp := subseq (e, 0, at_pos);
  dom := lower (subseq (e, at_pos + 1));
  if (length (lp) > 64 or length (dom) < 4) return 0;
  m := regexp_match ('[A-Za-z0-9._%+-]+', lp);
  if (m is null or m <> lp) return 0;
  if (strstr (lp, '..') is not null or subseq (lp, 0, 1) = '.' or subseq (lp, length (lp) - 1) = '.') return 0;
  m := regexp_match ('([a-z0-9]([a-z0-9-]*[a-z0-9])?[.])+[a-z]{2,24}', dom);
  if (m is null or m <> dom) return 0;
  tld := subseq (dom, strrchr (dom, '.') + 1);
  if (strstr ('|test|invalid|localhost|localdomain|example|local|internal|lan|home|corp|', concat ('|', tld, '|')) is not null) return 0;
  if (strstr ('|example.com|example.org|example.net|', concat ('|', dom, '|')) is not null) return 0;
  if (dom like '%.example.com' or dom like '%.example.org' or dom like '%.example.net') return 0;
  return 1;
}
;

-- The SMTP envelope sender ("MAIL FROM") for every message the weblog sends.
-- Bounces go to the envelope sender, not to the From header, so
-- weblog:newsletterBounceAddress lets a site send them to a mailbox made for
-- that instead of its support address. Unset, it is the From address as before.
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_ENVELOPE_FROM (IN coll VARCHAR, IN from_name VARCHAR, IN from_addr VARCHAR)
{
  declare b varchar;
  b := trim (DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterBounceAddress', ''));
  if (b = '' or strchr (b, '@') is null) b := from_addr;
  return sprintf ('%s <%s>', from_name, b);
}
;

-- A salted hash that stands for "who is asking", for the per-visitor limit.
-- The raw address is never stored. Behind a proxy on this machine or network
-- (a private address), the real client is the first X-Forwarded-For entry; a
-- direct connection from the internet cannot spoof it.
CREATE PROCEDURE DB.DBA.WEBLOG_SUBSCRIBE_SOURCE ()
{
  declare ip, xff, salt, ln varchar;
  declare lines any;
  declare i, c integer;
  declare exit handler for sqlstate '*' { return 'unknown'; };
  ip := http_client_ip ();
  if (ip is null) ip := '';
  if (ip like '127.%' or ip like '10.%' or ip like '192.168.%' or ip = '::1' or ip like '172.16.%' or ip like '172.17.%' or ip like '172.18.%' or ip like '172.19.%'
      or ip like '172.2_.%' or ip like '172.30.%' or ip like '172.31.%')
  {
    lines := http_request_header ();
    for (i := 0; i < length (lines); i := i + 1)
    {
      ln := cast (aref (lines, i) as varchar);
      if (lower (subseq (ln, 0, 16)) = 'x-forwarded-for:')
      {
        xff := trim (replace (replace (subseq (ln, 16), chr (13), ''), chr (10), ''));
        c := strchr (xff, ',');
        if (c is not null) xff := trim (subseq (xff, 0, c));
        if (xff <> '') ip := xff;
      }
    }
  }
  salt := registry_get ('weblog_subscribe_salt');
  if (not isstring (salt) or length (salt) < 16)
  {
    salt := md5 (concat (uuid (), uuid ()));
    registry_set ('weblog_subscribe_salt', salt);
  }
  return md5 (concat (salt, '|', ip));
}
;

-- Delete confirmation requests nobody confirmed (default: after 3 days;
-- weblog:newsletterPendingDays) and send-log rows older than two days. A
-- pending row is only a request made in someone's name, so keeping it holds
-- the address of a person who never agreed to be on the list.
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_PURGE_PENDING (IN dav_collection VARCHAR, IN days INTEGER := 0)
{
  declare coll varchar;
  declare n integer;
  coll := trim (dav_collection);
  if (subseq (coll, length (coll) - 1) <> '/') coll := coll || '/';
  if (days is null or days < 1)
    days := atoi (DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterPendingDays', '3'));
  if (days is null or days < 1) days := 3;
  n := (select count (*) from DB.DBA.WEBLOG_SUBSCRIBER
         where WS_DAV_COLLECTION = coll and WS_STATUS = 'pending' and WS_CONFIRMED_AT is null
           and WS_SUBSCRIBED_AT < dateadd ('day', 0 - days, now ()));
  delete from DB.DBA.WEBLOG_SUBSCRIBER
   where WS_DAV_COLLECTION = coll and WS_STATUS = 'pending' and WS_CONFIRMED_AT is null
     and WS_SUBSCRIBED_AT < dateadd ('day', 0 - days, now ());
  delete from DB.DBA.WEBLOG_SUBSCRIBE_LOG where WSL_AT < dateadd ('day', -2, now ());
  commit work;
  return sprintf ('{"purged":%d,"older_than_days":%d}', n, days);
}
;

-- Run the purge daily as a scheduled event (like WEBLOG_NEWSLETTER_SCHEDULE_DIGEST).
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_SCHEDULE_PURGE (IN event_name VARCHAR, IN dav_collection VARCHAR, IN interval_minutes INTEGER := 1440)
{
  declare sql_text VARCHAR;
  if (event_name is null or trim (event_name) = '')
    SIGNAL ('22023', 'event_name is required');
  if (interval_minutes is null or interval_minutes < 1)
    interval_minutes := 1440;
  if (strstr (dav_collection, chr (39)) is not null)
    SIGNAL ('22023', 'dav_collection must not contain single quote');
  sql_text := sprintf ('DB.DBA.WEBLOG_NEWSLETTER_PURGE_PENDING (''%s'')', dav_collection);
  INSERT REPLACING DB.DBA.SYS_SCHEDULED_EVENT (SE_NAME, SE_START, SE_INTERVAL, SE_SQL)
  VALUES (event_name, now (), interval_minutes, sql_text);
  return sprintf ('{"ok":true,"event":"%V","interval_minutes":%d,"sql":"%V"}', event_name, interval_minutes, sql_text);
}
;

CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_SUBSCRIBE (IN dav_collection VARCHAR, IN email VARCHAR, IN country VARCHAR, IN confirm_base_url VARCHAR)
{
  declare coll, tok, from_addr, from_name, confirm_base, public_route, smtp_server, subj, body, existing_status, neutral, envelope, src, tripped VARCHAR;
  declare existing_count, cap_h, cap_d, cap_s, n_h, n_d, n_s INTEGER;
  declare existing_at DATETIME;
  declare akey, last_alert, pkey, last_purge any;

  -- One reply for "sent", "already subscribed" and "asked again a moment ago",
  -- so the form cannot be used to find out who is on the list.
  neutral := 'Almost there -- check your inbox and click the confirmation link.';

  coll := trim (dav_collection);
  if (subseq (coll, length (coll) - 1) <> '/') coll := coll || '/';
  if (email is null) email := '';
  -- ISO code or null: the form posts a code, but this is also the
  -- boundary for any hand-crafted POST, so free text is never stored.
  country := DB.DBA.WEBLOG_COUNTRY_NORMALIZE (country);
  -- Lowercased, not just trimmed: WEBLOG_SUBSCRIBER_UQ's unique index is on
  -- the literal (WS_DAV_COLLECTION, WS_EMAIL) VARCHAR pair, so without this
  -- "John@x.com" and "john@x.com" would pass it as two distinct rows for
  -- what is the same real address.
  email := lower (trim (email));
  -- Anything that is not a plain, deliverable address is refused BEFORE it is
  -- stored or mailed (a scanner posted SQL-injection probes here on 2026-12-02
  -- and each one was stored as a subscriber and sent a confirmation email).
  if (DB.DBA.WEBLOG_EMAIL_VALID (email) = 0)
    return 'Please provide a valid email address.';

  -- Housekeeping, at most once an hour: unconfirmed requests older than
  -- weblog:newsletterPendingDays (default 3) are deleted.
  pkey := concat ('weblog_subscribe_purge:', coll);
  last_purge := registry_get (pkey);
  if (not isstring (last_purge) or stringdate (last_purge) < dateadd ('hour', -1, now ()))
  {
    registry_set (pkey, datestring (now ()));
    {
      declare exit handler for sqlstate '*' { ; };
      DB.DBA.WEBLOG_NEWSLETTER_PURGE_PENDING (coll);
    }
  }

  existing_count := 0;
  existing_status := null;
  existing_at := null;
  for (select WS_STATUS as _s, WS_SUBSCRIBED_AT as _at from DB.DBA.WEBLOG_SUBSCRIBER
        where WS_DAV_COLLECTION = coll and WS_EMAIL = email) do
  {
    existing_count := existing_count + 1;
    existing_status := _s;
    existing_at := _at;
  }

  if (existing_count > 0 and existing_status = 'confirmed')
    return neutral;

  -- The same address asked again within 15 minutes: the first email is still
  -- on its way. Do not send another (nor rotate the token, which would kill
  -- the link in it).
  if (existing_count > 0 and existing_at is not null and existing_at > dateadd ('minute', -15, now ()))
    return neutral;

  -- Limits on how many confirmation emails can be triggered, all counted from
  -- the send log. Real visitors never notice them: a weblog gets a handful of
  -- sign-ups a month. A run of different addresses (subscription bombing
  -- fills strangers' inboxes with mail from your sender, one address at a
  -- time, a few an hour) is what they stop.
  --   per visitor  weblog:newsletterMaxConfirmPerSource  default 3 an hour
  --   per weblog   weblog:newsletterMaxConfirmPerHour    default 10 an hour
  --   per weblog   weblog:newsletterMaxConfirmPerDay     default 40 a day
  src := DB.DBA.WEBLOG_SUBSCRIBE_SOURCE ();
  cap_s := atoi (DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterMaxConfirmPerSource', '3'));
  cap_h := atoi (DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterMaxConfirmPerHour', '10'));
  cap_d := atoi (DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterMaxConfirmPerDay', '40'));
  if (cap_s is null or cap_s < 1) cap_s := 3;
  if (cap_h is null or cap_h < 1) cap_h := 10;
  if (cap_d is null or cap_d < 1) cap_d := 40;
  n_s := (select count (*) from DB.DBA.WEBLOG_SUBSCRIBE_LOG where WSL_COLL = coll and WSL_SRC = src and WSL_AT > dateadd ('hour', -1, now ()));
  n_h := (select count (*) from DB.DBA.WEBLOG_SUBSCRIBE_LOG where WSL_COLL = coll and WSL_AT > dateadd ('hour', -1, now ()));
  n_d := (select count (*) from DB.DBA.WEBLOG_SUBSCRIBE_LOG where WSL_COLL = coll and WSL_AT > dateadd ('day', -1, now ()));
  tripped := '';
  if (n_s >= cap_s) tripped := 'visitor';
  else if (n_h >= cap_h) tripped := 'hour';
  else if (n_d >= cap_d) tripped := 'day';
  if (tripped <> '')
  {
    -- One visitor over their own limit is not worth an email; the weblog-wide
    -- limits tripping is, at most once an hour.
    if (tripped <> 'visitor')
    {
      akey := concat ('weblog_subscribe_cap_alert:', coll);
      last_alert := registry_get (akey);
      if (not isstring (last_alert) or stringdate (last_alert) < dateadd ('hour', -1, now ()))
      {
        registry_set (akey, datestring (now ()));
        {
          declare exit handler for sqlstate '*' { ; };
          DB.DBA.WEBLOG_NEWSLETTER_NOTIFY_ADMIN (coll, 'subscribe requests are being throttled',
            sprintf ('Subscription confirmations are being refused: %d in the last hour (limit %d), %d in the last day (limit %d). If you expect real sign-ups, raise weblog:newsletterMaxConfirmPerHour or weblog:newsletterMaxConfirmPerDay; if not, someone may be feeding addresses into the subscribe form. Unconfirmed requests are deleted after %s day(s).',
              n_h, cap_h, n_d, cap_d, DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterPendingDays', '3')));
        }
      }
    }
    return 'We are receiving a lot of requests right now. Please try again later.';
  }

  -- Not predictable from the address or the clock: two random UUIDs.
  tok := md5 (concat (uuid (), '|', uuid (), '|', email));

  if (existing_count > 0)
  {
    update DB.DBA.WEBLOG_SUBSCRIBER
       set WS_TOKEN = tok, WS_STATUS = 'pending', WS_COUNTRY = country, WS_SUBSCRIBED_AT = now ()
     where WS_DAV_COLLECTION = coll and WS_EMAIL = email;
  }
  else
  {
    insert into DB.DBA.WEBLOG_SUBSCRIBER (WS_DAV_COLLECTION, WS_EMAIL, WS_COUNTRY, WS_STATUS, WS_TOKEN, WS_SUBSCRIBED_AT)
      values (coll, email, country, 'pending', tok, now ());
  }
  insert into DB.DBA.WEBLOG_SUBSCRIBE_LOG (WSL_AT, WSL_COLL, WSL_SRC) values (now (), coll, src);
  DB.DBA.WEBLOG_NEWSLETTER_TRY_DASHBOARD_REFRESH (coll);

  from_name := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterFromName', 'Weblog Newsletter');
  from_addr := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterFromAddress', 'noreply@localhost');
  confirm_base := trim (coalesce (confirm_base_url, ''));
  if (confirm_base = '')
    confirm_base := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterConfirmBaseUrl', '');
  -- Links must point at the PUBLIC route, not the internal DAV path -- the
  -- deploy proc records this as a collection property since it's the only
  -- place that ever tells us the two need not match.
  public_route := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:publicRoute', coll);

  smtp_server := DB.DBA.WEBLOG_NEWSLETTER_RESOLVE_SMTP (coll);
  if (smtp_server is null or trim (smtp_server) = '')
    return 'Subscribed -- but no mail server is configured yet. Ask the site operator to set weblog:newsletterSmtpServer or the server DefaultMailServer, then subscribe again.';

  {
    declare confirm_url VARCHAR;
    confirm_url := sprintf ('%s%s?nl_action=confirm&token=%s', confirm_base, public_route, tok);
    subj := DB.DBA.WEBLOG_RENDER_EMAIL_TEMPLATE (coll, 'weblog:emailSubjectConfirm',
      '{{WEBLOG_TITLE}}: confirm your subscription', vector ('{{WEBLOG_TITLE}}', from_name));
    body := DB.DBA.WEBLOG_RENDER_EMAIL_TEMPLATE (coll, 'weblog:emailBodyConfirm',
      'Please confirm your subscription by opening this link:\r\n\r\n{{CONFIRM_URL}}\r\n\r\nIf you did not request this, ignore this message -- you will not be subscribed unless you open the link.\r\n',
      vector ('{{WEBLOG_TITLE}}', from_name, '{{CONFIRM_URL}}', confirm_url));
  }

  {
    declare unsub_url, bulk_hdrs VARCHAR;
    declare exit handler for sqlstate '*'
    {
      return 'Subscribed -- but the confirmation email could not be sent right now (the mail server is unreachable). Ask the site operator to check weblog:newsletterSmtpServer, then subscribe again.';
    };
    -- The token already resolves against WEBLOG_NEWSLETTER_UNSUBSCRIBE even
    -- while still 'pending', so this is a real, working escape hatch, not
    -- just a header placeholder.
    unsub_url := sprintf ('%s%s?nl_action=unsubscribe&token=%s', confirm_base, public_route, tok);
    bulk_hdrs := DB.DBA.WEBLOG_NEWSLETTER_BULK_HEADERS (coll, from_addr, from_name, email, unsub_url);
    envelope := DB.DBA.WEBLOG_NEWSLETTER_ENVELOPE_FROM (coll, from_name, from_addr);
    smtp_send (smtp_server, envelope, email,
      DB.DBA.WEBLOG_NEWSLETTER_MIME_MESSAGE (subj, bulk_hdrs, body,
        DB.DBA.WEBLOG_NEWSLETTER_HTML_SHELL (subj,
          DB.DBA.WEBLOG_NEWSLETTER_TEXT_TO_HTML ('Confirm your subscription', body,
            sprintf ('%s%s?nl_action=confirm&token=%s', confirm_base, public_route, tok), 'Confirm subscription'),
          from_name, unsub_url, '', sprintf ('One click to confirm your subscription to %s.', from_name),
          concat (confirm_base, public_route),
          DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterPostalAddress', ''), coll)));
  }

  return neutral;
}
;

-- Assert or retract schema:Person/schema:email triples for a confirmed
-- subscriber. assert_flag: 1 = assert, 0 = retract. Uses the standard
-- Virtuoso idiom of executing a SPARQL statement string via exec() for
-- writes (inline `(sparql ...)` subquery syntax only covers SELECT).
-- name is optional (default null, meaning "no schema:name triple") --
-- WEBLOG_NEWSLETTER_UNSUBSCRIBE must pass the SAME name value that was
-- asserted at confirm/import time, since "delete from graph {...}" removes
-- exactly the listed triples (SPARQL Update's DELETE DATA semantics, not a
-- pattern match) -- a retract missing the name triple would silently leave
-- a stale schema:name behind in the mirror graph after unsubscribe.
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_MIRROR_RDF (IN dav_collection VARCHAR, IN email VARCHAR, IN assert_flag INTEGER, IN name VARCHAR := null)
{
  declare coll, graph_iri, subject_iri, verb, stmt, name_triple VARCHAR;
  declare exit handler for sqlstate '*' { return; };

  coll := trim (dav_collection);
  if (subseq (coll, length (coll) - 1) <> '/') coll := coll || '/';
  -- A stable, collection-scoped URN rather than an HTTP IRI, since this
  -- procedure has no request context (host/scheme) to build one from.
  graph_iri := concat ('urn:weblog:newsletter-subscribers:', coll);
  subject_iri := concat (graph_iri, ':', md5 (email));

  name_triple := '';
  if (name is not null and trim (name) <> '')
    name_triple := concat (' ; schema:name ', concat ('"""', replace (replace (trim (name), '\\', '\\\\'), '"', '\\"'), '"""'));

  -- INSERT and DELETE take different graph-clause keywords in SPARQL Update
  -- (INTO GRAPH vs FROM GRAPH) -- they are not interchangeable via one verb
  -- substituted into an "%s into graph" template.
  verb := case when assert_flag = 1 then 'insert into graph' else 'delete from graph' end;
  stmt := sprintf (
    'sparql prefix schema: <https://schema.org/> %s <%s> { <%s> a schema:Person ; schema:email %s%s }',
    verb, graph_iri, subject_iri, concat ('"""', replace (replace (email, '\\', '\\\\'), '"', '\\"'), '"""'), name_triple);
  exec (stmt);
}
;

CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_CONFIRM (IN token VARCHAR)
{
  declare coll, email, mirror_rdf VARCHAR;
  declare found_count INTEGER;

  found_count := 0;
  coll := null;
  email := null;
  for (select WS_DAV_COLLECTION as _c, WS_EMAIL as _e from DB.DBA.WEBLOG_SUBSCRIBER where WS_TOKEN = trim (token)) do
  {
    found_count := found_count + 1;
    coll := _c;
    email := _e;
  }
  if (found_count = 0)
    return 'This confirmation link is invalid or has already been used.';

  update DB.DBA.WEBLOG_SUBSCRIBER set WS_STATUS = 'confirmed', WS_CONFIRMED_AT = now () where WS_TOKEN = trim (token);
  DB.DBA.WEBLOG_NEWSLETTER_TRY_DASHBOARD_REFRESH (coll);

  mirror_rdf := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterMirrorRdf', 'true');
  if (lower (mirror_rdf) = 'true')
    DB.DBA.WEBLOG_NEWSLETTER_MIRROR_RDF (coll, email, 1);

  DB.DBA.WEBLOG_NEWSLETTER_NOTIFY_ADMIN (coll, 'new subscriber confirmed',
    sprintf ('%s just confirmed their subscription.', email));

  return 'Subscription confirmed -- thank you! You will receive the weblog digest at this address.';
}
;

-- notify: 0 (default) = the person unsubscribing IS the one who clicked the
-- link, so the on-page confirmation text below is all they need. 1 = an
-- admin unsubscribed them on the dashboard's behalf -- they have no other
-- visibility into that, so send a final email confirming the new state of
-- affairs (mirrors the activation-notice email sent on admin import, just
-- the reverse). Soft-fails like every other send in this file: a missing or
-- unreachable mail server never blocks the unsubscribe itself.
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_UNSUBSCRIBE (IN token VARCHAR, IN notify INTEGER := 0)
{
  declare coll, email, uname VARCHAR;
  declare found_count INTEGER;

  found_count := 0;
  coll := null;
  email := null;
  uname := null;
  for (select WS_DAV_COLLECTION as _c, WS_EMAIL as _e, WS_NAME as _n from DB.DBA.WEBLOG_SUBSCRIBER where WS_TOKEN = trim (token)) do
  {
    found_count := found_count + 1;
    coll := _c;
    email := _e;
    uname := _n;
  }
  if (found_count = 0)
    return 'This unsubscribe link is invalid or has already been used.';

  update DB.DBA.WEBLOG_SUBSCRIBER set WS_STATUS = 'unsubscribed' where WS_TOKEN = trim (token);
  DB.DBA.WEBLOG_NEWSLETTER_TRY_DASHBOARD_REFRESH (coll);
  DB.DBA.WEBLOG_NEWSLETTER_MIRROR_RDF (coll, email, 0, uname);

  if (notify = 1)
    DB.DBA.WEBLOG_NEWSLETTER_SEND_UNSUBSCRIBE_NOTICE (coll, email, uname, trim (token));

  return 'You have been unsubscribed. Sorry to see you go.';
}
;

-- Final message to a subscriber removed via the admin dashboard, confirming
-- the new state of affairs (no longer subscribed) and how to resubscribe if
-- it was a mistake. Silent no-op (returns 0) if no mail server is
-- configured -- matches WEBLOG_NEWSLETTER_SEND_ACTIVATION's convention.
-- token is optional -- import paths that predate this parameter, or any
-- other future caller without a token handy, still get a working notice
-- email, just without a redundant (they're already off the list) but
-- conventional List-Unsubscribe header pointing back at the same link.
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_SEND_UNSUBSCRIBE_NOTICE (IN dav_collection VARCHAR, IN email VARCHAR, IN name VARCHAR := null, IN token VARCHAR := null)
{
  declare coll, from_addr, from_name, public_route, smtp_server, subj, greeting, body, msg, unsub_url, bulk_hdrs VARCHAR;
  declare base_url, blog_url, body_html VARCHAR;
  declare exit handler for sqlstate '*' { return 0; };

  coll := trim (dav_collection);
  if (subseq (coll, length (coll) - 1) <> '/') coll := coll || '/';

  from_name := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterFromName', 'Weblog Newsletter');
  from_addr := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterFromAddress', 'noreply@localhost');
  public_route := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:publicRoute', coll);

  smtp_server := DB.DBA.WEBLOG_NEWSLETTER_RESOLVE_SMTP (coll);
  if (smtp_server is null or trim (smtp_server) = '') return 0;

  -- Absolute links: a bare route like "/weblog/" means nothing inside a
  -- mail client (and a relative List-Unsubscribe header is unusable).
  -- Falls back to the route only if no base URL is configured.
  base_url := trim (DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterConfirmBaseUrl', ''));
  if (base_url <> '' and subseq (base_url, length (base_url) - 1) = '/') base_url := subseq (base_url, 0, length (base_url) - 1);
  blog_url := concat (base_url, public_route);

  unsub_url := null;
  if (token is not null and trim (token) <> '')
    unsub_url := sprintf ('%s?nl_action=unsubscribe&token=%s', blog_url, trim (token));

  greeting := case when name is not null and trim (name) <> '' then sprintf ('Hi %s,\r\n\r\n', trim (name)) else '' end;
  subj := DB.DBA.WEBLOG_RENDER_EMAIL_TEMPLATE (coll, 'weblog:emailSubjectUnsubscribeNotice',
    '{{WEBLOG_TITLE}}: you have been unsubscribed', vector ('{{WEBLOG_TITLE}}', from_name));
  -- {{RESUBSCRIBE_URL}} is the weblog's name linked to its URL: in the
  -- HTML part a real link labelled with the name, in the plain-text part
  -- "Name <URL>" (plain text can't carry link text).
  body := DB.DBA.WEBLOG_RENDER_EMAIL_TEMPLATE (coll, 'weblog:emailBodyUnsubscribeNotice',
    '{{GREETING}}You have been removed from the {{WEBLOG_TITLE}} mailing list by the site administrator. You will not receive any further digest emails at this address.\r\n\r\nIf this was a mistake, you can subscribe again at any time:\r\n\r\n{{RESUBSCRIBE_URL}}\r\n',
    vector ('{{WEBLOG_TITLE}}', from_name, '{{GREETING}}', greeting, '{{RESUBSCRIBE_URL}}', sprintf ('%s <%s>', from_name, blog_url)));
  body_html := DB.DBA.WEBLOG_RENDER_EMAIL_TEMPLATE (coll, 'weblog:emailBodyUnsubscribeNotice',
    '{{GREETING}}You have been removed from the {{WEBLOG_TITLE}} mailing list by the site administrator. You will not receive any further digest emails at this address.\r\n\r\nIf this was a mistake, you can subscribe again at any time:\r\n\r\n{{RESUBSCRIBE_URL}}\r\n',
    vector ('{{WEBLOG_TITLE}}', from_name, '{{GREETING}}', greeting, '{{RESUBSCRIBE_URL}}', blog_url));
  bulk_hdrs := DB.DBA.WEBLOG_NEWSLETTER_BULK_HEADERS (coll, from_addr, from_name, email, unsub_url);
  msg := DB.DBA.WEBLOG_NEWSLETTER_MIME_MESSAGE (subj, bulk_hdrs, body,
    DB.DBA.WEBLOG_NEWSLETTER_HTML_SHELL (subj,
      DB.DBA.WEBLOG_NEWSLETTER_TEXT_TO_HTML ('You have been unsubscribed', body_html, null, null, blog_url, from_name),
      from_name, null, '', sprintf ('You will not receive further emails from %s.', from_name),
      case when base_url = '' then null else blog_url end,
      DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterPostalAddress', ''), coll));

  smtp_send (smtp_server, DB.DBA.WEBLOG_NEWSLETTER_ENVELOPE_FROM (coll, from_name, from_addr), email, msg);
  return 1;
}
;

-- ==========================================================================
-- Admin bulk onboarding (CSV / RDF import) -- NOT the public double-opt-in
-- subscribe form. This is an admin-only dashboard action: the admin is
-- vouching for the list (e.g. migrating an existing mailing list), so
-- imported rows land as 'confirmed' immediately rather than 'pending'.
-- Every imported subscriber still gets an activation-notice email with an
-- unsubscribe link -- ignoring it leaves them subscribed, clicking
-- unsubscribe removes them -- so nobody is silently enrolled with no way
-- out even though there is no confirm-click step.
-- ==========================================================================

-- Notify one newly-imported subscriber that they were added, with an
-- unsubscribe escape hatch. Distinct copy from the double-opt-in confirm
-- email (there is nothing to click to "activate" -- they already are).
-- Silent no-op (returns 0) if no mail server is configured, matching the
-- rest of this file's soft-fail-on-missing-SMTP convention.
-- subject_override / body_override: a welcome message given on the import
-- form for this batch only; blank = the saved weblog:emailSubjectActivation /
-- weblog:emailBodyActivation template (or the built-in default).
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_SEND_ACTIVATION (IN dav_collection VARCHAR, IN email VARCHAR, IN token VARCHAR, IN name VARCHAR := null,
  IN subject_override VARCHAR := null, IN body_override VARCHAR := null)
{
  declare coll, from_addr, from_name, base_url, public_route, smtp_server, subj, greeting, body, msg, unsub_url, bulk_hdrs VARCHAR;
  declare blog_url, person, first_name, admin_name, text_body, subj_src, body_src VARCHAR;
  declare tokens any;
  declare exit handler for sqlstate '*' { return 0; };

  coll := trim (dav_collection);
  if (subseq (coll, length (coll) - 1) <> '/') coll := coll || '/';

  from_name := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterFromName', 'Weblog Newsletter');
  from_addr := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterFromAddress', 'noreply@localhost');
  public_route := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:publicRoute', coll);
  base_url := trim (DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterConfirmBaseUrl', ''));
  if (base_url = '') return 0;
  if (subseq (base_url, length (base_url) - 1) = '/') base_url := subseq (base_url, 0, length (base_url) - 1);

  smtp_server := DB.DBA.WEBLOG_NEWSLETTER_RESOLVE_SMTP (coll);
  if (smtp_server is null or trim (smtp_server) = '') return 0;

  greeting := case when name is not null and trim (name) <> '' then sprintf ('Hi %s,\r\n\r\n', trim (name)) else '' end;
  unsub_url := sprintf ('%s%s?nl_action=unsubscribe&token=%s', base_url, public_route, token);
  blog_url := concat (base_url, public_route);
  -- Personalization placeholders. {{NAME}} / {{FIRST_NAME}} fall back to
  -- "Subscriber" when the import carried no name, so "Dear {{NAME}}," never
  -- renders as "Dear ,". {{ADMIN_NAME}} signs the message: weblog:adminName
  -- (Email Server Config), else the sender name.
  person := trim (coalesce (name, ''));
  if (person = '') person := 'Subscriber';
  first_name := person;
  if (strchr (first_name, ' ') is not null) first_name := subseq (first_name, 0, strchr (first_name, ' '));
  admin_name := trim (DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:adminName', ''));
  if (admin_name = '') admin_name := from_name;
  tokens := vector ('{{WEBLOG_TITLE}}', from_name, '{{GREETING}}', greeting, '{{UNSUBSCRIBE_URL}}', unsub_url,
    '{{NAME}}', person, '{{FIRST_NAME}}', first_name, '{{EMAIL}}', email,
    '{{ADMIN_NAME}}', admin_name, '{{WEBLOG_URL}}', blog_url);
  -- A per-import message wins over the saved template: an empty property
  -- name makes WEBLOG_RENDER_EMAIL_TEMPLATE use the given text as-is.
  subj_src := case when trim (coalesce (subject_override, '')) <> '' then '' else 'weblog:emailSubjectActivation' end;
  body_src := case when trim (coalesce (body_override, '')) <> '' then '' else 'weblog:emailBodyActivation' end;
  subj := DB.DBA.WEBLOG_RENDER_EMAIL_TEMPLATE (coll, subj_src,
    case when subj_src = '' then trim (subject_override) else '{{WEBLOG_TITLE}}: you have been added to our mailing list' end, tokens);
  body := DB.DBA.WEBLOG_RENDER_EMAIL_TEMPLATE (coll, body_src,
    case when body_src = '' then body_override else '{{GREETING}}You have been added to the {{WEBLOG_TITLE}} mailing list by the site administrator.\r\n\r\nIf you would rather not receive it, you can unsubscribe at any time:\r\n\r\n{{UNSUBSCRIBE_URL}}\r\n\r\nNo action is needed if you would like to stay on the list.\r\n' end,
    tokens);
  -- {{UNSUBSCRIBE_URL}} is optional in the message: the HTML footer and the
  -- List-Unsubscribe header always carry the link; the plain-text part gets
  -- it appended when the message itself leaves it out.
  text_body := body;
  if (strstr (body, unsub_url) is null)
    text_body := concat (body, '\r\n--\r\nTo unsubscribe: ', unsub_url, '\r\n');
  bulk_hdrs := DB.DBA.WEBLOG_NEWSLETTER_BULK_HEADERS (coll, from_addr, from_name, email, unsub_url);
  msg := DB.DBA.WEBLOG_NEWSLETTER_MIME_MESSAGE (subj, bulk_hdrs, text_body,
    DB.DBA.WEBLOG_NEWSLETTER_HTML_SHELL (subj,
      -- Just "Welcome": the masthead right above already names the weblog.
      DB.DBA.WEBLOG_NEWSLETTER_TEXT_TO_HTML ('Welcome', body,
        concat (base_url, public_route), 'Visit the weblog'),
      from_name, unsub_url, '', sprintf ('You have been added to the %s mailing list.', from_name),
      concat (base_url, public_route),
      DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterPostalAddress', ''), coll));

  smtp_send (smtp_server, DB.DBA.WEBLOG_NEWSLETTER_ENVELOPE_FROM (coll, from_name, from_addr), email, msg);
  return 1;
}
;

-- Add ONE subscriber as already-confirmed. Shared by the CSV, RDF, and
-- manual-entry import paths below. name is optional (default null).
-- Returns 1 if a row was inserted/reactivated, 0 if skipped (blank/invalid
-- email, or already 'confirmed' -- re-importing an existing confirmed
-- subscriber is a harmless no-op, not a re-notify).
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_IMPORT_ONE (IN dav_collection VARCHAR, IN email VARCHAR, IN country VARCHAR, IN name VARCHAR := null,
  IN welcome_subject VARCHAR := null, IN welcome_body VARCHAR := null)
{
  declare coll, tok, mirror_rdf VARCHAR;
  declare existing_count INTEGER;
  declare existing_status VARCHAR;
  declare exit handler for sqlstate '*' { return 0; };

  coll := trim (dav_collection);
  if (subseq (coll, length (coll) - 1) <> '/') coll := coll || '/';
  if (email is null) return 0;
  -- CSV/RDF imports may carry a code or a name; store the ISO code or null.
  country := DB.DBA.WEBLOG_COUNTRY_NORMALIZE (country);
  -- Lowercased -- see WEBLOG_NEWSLETTER_SUBSCRIBE's comment on the same
  -- line for why.
  email := lower (trim (email));
  if (email = '' or strchr (email, '@') is null or strchr (email, '.') is null)
    return 0;
  if (name is not null and trim (name) = '') name := null;

  existing_count := 0;
  existing_status := null;
  for (select WS_STATUS as _s from DB.DBA.WEBLOG_SUBSCRIBER where WS_DAV_COLLECTION = coll and WS_EMAIL = email) do
  {
    existing_count := existing_count + 1;
    existing_status := _s;
  }
  if (existing_count > 0 and existing_status = 'confirmed')
    return 0;

  tok := md5 (concat (email, cast (now () as varchar), cast (rnd (1000000000) as varchar), cast (rnd (1000000000) as varchar)));

  if (existing_count > 0)
  {
    update DB.DBA.WEBLOG_SUBSCRIBER
       set WS_TOKEN = tok, WS_STATUS = 'confirmed', WS_COUNTRY = country, WS_NAME = name, WS_SUBSCRIBED_AT = now (), WS_CONFIRMED_AT = now ()
     where WS_DAV_COLLECTION = coll and WS_EMAIL = email;
  }
  else
  {
    insert into DB.DBA.WEBLOG_SUBSCRIBER (WS_DAV_COLLECTION, WS_EMAIL, WS_COUNTRY, WS_NAME, WS_STATUS, WS_TOKEN, WS_SUBSCRIBED_AT, WS_CONFIRMED_AT)
      values (coll, email, country, name, 'confirmed', tok, now (), now ());
  }

  mirror_rdf := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterMirrorRdf', 'true');
  if (lower (mirror_rdf) = 'true')
    DB.DBA.WEBLOG_NEWSLETTER_MIRROR_RDF (coll, email, 1, name);

  DB.DBA.WEBLOG_NEWSLETTER_SEND_ACTIVATION (coll, email, tok, name, welcome_subject, welcome_body);
  return 1;
}
;

-- Bulk-onboard subscribers from a CSV file's raw text: a header row naming
-- "email" (required) and optionally "country", one subscriber per
-- following row. Header matching is case-insensitive and order-independent;
-- unrecognized columns are ignored. Naive comma-split (no quoted-field
-- support) -- adequate for a two-column email/country export, not a
-- general CSV parser.
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_IMPORT_CSV (IN dav_collection VARCHAR, IN csv_text VARCHAR,
  IN welcome_subject VARCHAR := null, IN welcome_body VARCHAR := null)
{
  declare coll VARCHAR;
  declare lines, cols any;
  declare i, email_col, country_col, name_col, imported, skipped, total_rows INTEGER;
  declare exit handler for sqlstate '*' { return 'Could not parse the uploaded CSV file.'; };

  coll := trim (dav_collection);
  if (subseq (coll, length (coll) - 1) <> '/') coll := coll || '/';
  if (csv_text is null or trim (csv_text) = '')
    return 'The uploaded CSV file is empty.';

  csv_text := replace (csv_text, '\r\n', '\n');
  csv_text := replace (csv_text, '\r', '\n');
  lines := split_and_decode (csv_text, 0, '\0\0\n');
  if (length (lines) < 2)
    return 'The CSV file needs a header row plus at least one subscriber row.';

  cols := split_and_decode (lower (trim (aref (lines, 0))), 0, '\0\0,');
  email_col := -1;
  country_col := -1;
  name_col := -1;
  for (i := 0; i < length (cols); i := i + 1)
  {
    declare c VARCHAR;
    c := trim (aref (cols, i));
    if (c = 'email') email_col := i;
    else if (c = 'country') country_col := i;
    else if (c = 'name') name_col := i;
  }
  if (email_col = -1)
    return 'The CSV header row must include an "email" column.';

  imported := 0;
  skipped := 0;
  total_rows := 0;
  for (i := 1; i < length (lines); i := i + 1)
  {
    declare row_text VARCHAR;
    declare row_cols any;
    declare row_email, row_country, row_name VARCHAR;
    row_text := trim (aref (lines, i));
    if (row_text <> '')
    {
      total_rows := total_rows + 1;
      row_cols := split_and_decode (row_text, 0, '\0\0,');
      row_email := case when email_col < length (row_cols) then trim (aref (row_cols, email_col)) else '' end;
      row_country := case when country_col >= 0 and country_col < length (row_cols) then trim (aref (row_cols, country_col)) else null end;
      row_name := case when name_col >= 0 and name_col < length (row_cols) then trim (aref (row_cols, name_col)) else null end;
      if (DB.DBA.WEBLOG_NEWSLETTER_IMPORT_ONE (coll, row_email, row_country, row_name, welcome_subject, welcome_body) = 1)
        imported := imported + 1;
      else
        skipped := skipped + 1;
    }
  }

  return sprintf ('CSV import: %d row(s) processed, %d imported, %d skipped (already confirmed or invalid).', total_rows, imported, skipped);
}
;

-- Bulk-onboard subscribers from an RDF document, looking for schema:Person
-- entities with a schema:email (and optional schema:addressCountry).
-- rdf_format dispatch:
--   'turtle' | 'ntriples' | 'nquads' | 'trig' -- loaded via DB.DBA.TTLP (the
--     same Turtle-family parser handles all four; confirmed live for
--     turtle and ntriples 2026-09-22 -- trig/nquads share the same parser
--     but were not individually re-verified) into a throwaway scratch
--     graph, queried via a dynamically-built SPARQL SELECT run through
--     exec()'s extended result-set form, then the scratch graph is
--     dropped. Matches both http:// and https:// schema.org, since real
--     documents in this skill's own corpus use both.
--   'jsonld' -- this Virtuoso instance has no lightweight raw-string
--     JSON-LD-to-RDF loader (JSONLD_TREE_TO_XML produced ~200KB of output
--     for a single trivial Person object -- not viable here, confirmed
--     live 2026-09-22), so JSON-LD is instead scanned as text for
--     "email"-style keys (bare "email", "schema:email", or the full
--     schema.org IRI as the key) and their quoted string value -- covers a
--     flat schema:Person JSON-LD export, the realistic shape for a
--     subscriber list, but does not do general JSON-LD context expansion.
--     Country is intentionally NOT extracted for JSON-LD imports (out of
--     scope rather than guessing at a nearby-key heuristic).
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_IMPORT_RDF (IN dav_collection VARCHAR, IN rdf_text VARCHAR, IN rdf_format VARCHAR,
  IN welcome_subject VARCHAR := null, IN welcome_body VARCHAR := null)
{
  declare coll, fmt, graph_iri VARCHAR;
  declare imported, skipped, total_rows INTEGER;
  declare exit handler for sqlstate '*' { return 'Could not parse the uploaded RDF file -- check it is valid for the selected format.'; };

  coll := trim (dav_collection);
  if (subseq (coll, length (coll) - 1) <> '/') coll := coll || '/';
  if (rdf_text is null or trim (rdf_text) = '')
    return 'The uploaded RDF file is empty.';

  fmt := lower (trim (coalesce (rdf_format, 'turtle')));
  imported := 0;
  skipped := 0;
  total_rows := 0;

  if (fmt = 'jsonld')
  {
    declare lc VARCHAR;
    declare needles any;
    declare ni, search_pos, guard INTEGER;

    lc := lower (rdf_text);
    needles := vector ('"email"', '"schema:email"', '"http://schema.org/email"', '"https://schema.org/email"');
    for (ni := 0; ni < length (needles); ni := ni + 1)
    {
      declare needle VARCHAR;
      declare kpos INTEGER;
      needle := aref (needles, ni);
      search_pos := 0;
      guard := 0;
      kpos := strstr (subseq (lc, search_pos), needle);
      while (kpos is not null and guard < 5000)
      {
        declare abs_kpos, after_key, colon_pos, qstart, val_start, qend INTEGER;
        declare found_email VARCHAR;
        abs_kpos := search_pos + kpos;
        after_key := abs_kpos + length (needle);
        colon_pos := strstr (subseq (lc, after_key), ':');
        if (colon_pos is not null)
        {
          qstart := strstr (subseq (lc, after_key + colon_pos + 1), '"');
          if (qstart is not null)
          {
            val_start := after_key + colon_pos + 1 + qstart + 1;
            qend := strstr (subseq (lc, val_start), '"');
            if (qend is not null)
            {
              found_email := trim (subseq (rdf_text, val_start, val_start + qend));
              total_rows := total_rows + 1;
              if (DB.DBA.WEBLOG_NEWSLETTER_IMPORT_ONE (coll, found_email, null, null, welcome_subject, welcome_body) = 1)
                imported := imported + 1;
              else
                skipped := skipped + 1;
            }
          }
        }
        search_pos := after_key;
        guard := guard + 1;
        if (search_pos >= length (lc))
          kpos := null;
        else
          kpos := strstr (subseq (lc, search_pos), needle);
      }
    }
  }
  else
  {
    declare state, msg, q VARCHAR;
    declare meta, rows any;
    declare ri INTEGER;

    graph_iri := sprintf ('urn:weblog:newsletter-import-scratch:%s', md5 (concat (coll, cast (now () as varchar), cast (rnd (1000000000) as varchar))));
    DB.DBA.TTLP (rdf_text, coll, graph_iri, 0);

    q := sprintf (
      'sparql prefix schemaS: <https://schema.org/> prefix schemaH: <http://schema.org/> select ?email ?country ?name from <%s> where { { ?p schemaS:email ?email } union { ?p schemaH:email ?email } optional { { ?p schemaS:addressCountry ?country } union { ?p schemaH:addressCountry ?country } } optional { { ?p schemaS:name ?name } union { ?p schemaH:name ?name } } }',
      graph_iri);
    state := '00000';
    exec (q, state, msg, vector (), 0, meta, rows);

    if (state = '00000')
    {
      for (ri := 0; ri < length (rows); ri := ri + 1)
      {
        declare row_email, row_country, row_name VARCHAR;
        row_email := cast (aref (aref (rows, ri), 0) as varchar);
        row_country := case when aref (aref (rows, ri), 1) is null then null else cast (aref (aref (rows, ri), 1) as varchar) end;
        row_name := case when aref (aref (rows, ri), 2) is null then null else cast (aref (aref (rows, ri), 2) as varchar) end;
        total_rows := total_rows + 1;
        if (DB.DBA.WEBLOG_NEWSLETTER_IMPORT_ONE (coll, row_email, row_country, row_name, welcome_subject, welcome_body) = 1)
          imported := imported + 1;
        else
          skipped := skipped + 1;
      }
    }

    delete from DB.DBA.RDF_QUAD where G = iri_to_id (graph_iri, 0);
  }

  if (total_rows = 0)
    return sprintf ('No schema:Person / schema:email entries were found in the uploaded %s file.', fmt);
  return sprintf ('%s import: %d entrie(s) found, %d imported, %d skipped (already confirmed or invalid).', fmt, total_rows, imported, skipped);
}
;

-- Remove every occurrence of a tag block (e.g. <script>...</script>) from
-- txt. Case-insensitive tag matching via a lower-cased scan, but the
-- returned text keeps the original casing (ASCII tag names only, so the
-- positions line up). Bounded by a 200-iteration guard so a malformed
-- unclosed tag can't loop forever -- it truncates the remainder instead.
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_STRIP_BLOCK (IN txt VARCHAR, IN open_tag VARCHAR, IN close_tag VARCHAR)
{
  declare result VARCHAR;
  declare op, cp, guard INTEGER;
  declare exit handler for sqlstate '*' { return txt; };

  -- NOTE: strchr/strrchr in this Virtuoso version match against a SET of
  -- characters (strpbrk-style), not a literal substring -- confirmed live
  -- 2026-09-22 (strchr against a real '<body' tag returned 0, matching on
  -- the leading '<' alone). strstr is the actual literal-substring search,
  -- returning a 0-based position or NULL, and is what every multi-character
  -- tag lookup in this file must use.
  result := txt;
  guard := 0;
  op := strstr (lower (result), open_tag);
  while (op is not null and guard < 200)
  {
    cp := strstr (subseq (lower (result), op), close_tag);
    if (cp is null)
    {
      result := subseq (result, 0, op);
      op := null;
    }
    else
    {
      result := concat (subseq (result, 0, op), subseq (result, op + cp + length (close_tag)));
      op := strstr (lower (result), open_tag);
    }
    guard := guard + 1;
  }
  return result;
}
;

-- Remove ONE specific element (the first one starting with open_needle,
-- e.g. '<div id="fnav"') by NESTING-DEPTH, not by nearest closing tag --
-- WEBLOG_NEWSLETTER_STRIP_BLOCK's nearest-close approach is wrong here
-- because a floating-nav widget contains its own nested <div>s (a header
-- row, a links list): stopping at the first </div> would truncate mid-
-- structure and leave the rest of the widget's markup dangling in the
-- output. This walks forward counting <tag_name ...> opens and </tag_name>
-- closes to find the TRUE matching close. Bounded by a 5000-iteration guard;
-- on anything unexpected (tag never closes, guard exceeded) it returns txt
-- unchanged rather than risk corrupting real content.
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_STRIP_ELEMENT (IN txt VARCHAR, IN open_needle VARCHAR, IN tag_name VARCHAR)
{
  declare lc, open_tag, close_tag VARCHAR;
  declare spos, gtpos, scan_pos, depth, next_open, next_close, elem_end, guard INTEGER;
  declare exit handler for sqlstate '*' { return txt; };

  lc := lower (txt);
  spos := strstr (lc, lower (open_needle));
  if (spos is null) return txt;
  gtpos := strstr (subseq (lc, spos), '>');
  if (gtpos is null) return txt;

  open_tag := concat ('<', lower (tag_name));
  close_tag := concat ('</', lower (tag_name));
  scan_pos := spos + gtpos + 1;
  depth := 1;
  elem_end := null;
  guard := 0;
  while (depth > 0 and guard < 5000)
  {
    next_open := strstr (subseq (lc, scan_pos), open_tag);
    next_close := strstr (subseq (lc, scan_pos), close_tag);
    if (next_close is null) return txt;
    if (next_open is not null and next_open < next_close)
    {
      depth := depth + 1;
      scan_pos := scan_pos + next_open + length (open_tag);
    }
    else
    {
      declare close_tag_end, close_gt INTEGER;
      depth := depth - 1;
      -- close_tag is '</div' etc, WITHOUT the trailing '>' -- close_tag_end
      -- lands right AT that '>', not past it, so it must be advanced one
      -- more step to the real tag boundary (confirmed live 2026-09-22: the
      -- off-by-one left a stray '>' character behind after removal).
      close_tag_end := scan_pos + next_close + length (close_tag);
      if (depth = 0)
      {
        close_gt := strstr (subseq (lc, close_tag_end), '>');
        elem_end := case when close_gt is not null then close_tag_end + close_gt + 1 else close_tag_end end;
      }
      scan_pos := close_tag_end;
    }
    guard := guard + 1;
  }
  if (elem_end is null) return txt;
  return concat (subseq (txt, 0, spos), subseq (txt, elem_end));
}
;

-- Collect the inner content of every <style>...</style> block in txt,
-- concatenated with a newline between blocks. Used by 'full' content mode
-- to carry a post's OWN stylesheet into its email instead of the earlier
-- approach of stripping all <style> and hand-authoring substitute CSS for
-- each widget class this generator family happens to use -- the source
-- stylesheet already defines every one of them correctly, including the
-- :root custom properties (var(--accent), ...) those rules depend on,
-- which a hand-authored substitute could never fully keep up with (this
-- skill hit that wall three separate times: comparison matrix, then the
-- synopsis "Layer concept" panel, then the Sources chips -- all the same
-- root cause). Bounded by a 200-iteration guard, matching
-- WEBLOG_NEWSLETTER_STRIP_BLOCK's.
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_EXTRACT_STYLE_BLOCKS (IN txt VARCHAR)
{
  declare lc, result VARCHAR;
  declare op, gtpos, bstart, cpos, guard INTEGER;
  declare exit handler for sqlstate '*' { return coalesce (result, ''); };

  if (txt is null) return '';
  result := '';
  lc := lower (txt);
  guard := 0;
  op := strstr (lc, '<style');
  while (op is not null and guard < 200)
  {
    gtpos := strstr (subseq (lc, op), '>');
    if (gtpos is null)
    {
      op := null;
    }
    else
    {
      bstart := op + gtpos + 1;
      cpos := strstr (subseq (lc, bstart), '</style');
      if (cpos is null)
      {
        op := null;
      }
      else
      {
        result := concat (result, subseq (txt, bstart, bstart + cpos), '\n');
        op := strstr (subseq (lc, bstart + cpos), '<style');
        if (op is not null) op := op + bstart + cpos;
      }
    }
    guard := guard + 1;
  }
  return result;
}
;

-- Extract a post's real <title> (same regex + entity-cleanup approach
-- index.vsp uses for its archive list), falling back to the bare filename
-- when extraction fails -- used to make newsletter emails read as "New
-- post: <em>Actual Title</em>" rather than a raw filename.
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_POST_TITLE (IN dav_collection VARCHAR, IN filename VARCHAR)
{
  declare coll, content, t VARCHAR;
  declare exit handler for sqlstate '*' { return filename; };

  coll := trim (dav_collection);
  if (subseq (coll, length (coll) - 1) <> '/') coll := coll || '/';
  content := '';
  for (select blob_to_string (subseq (RES_CONTENT, 0, case when length (RES_CONTENT) > 2000000 then 2000000 else length (RES_CONTENT) end)) as _c from WS.WS.SYS_DAV_RES where RES_FULL_PATH = coll || filename) do
  {
    content := _c;
  }
  -- Look for <title> wherever it sits, not only in the first 8000 bytes:
  -- generated pages can open with a large inline <style> block (the same
  -- fix as the weblog page's post list in deploy-weblog-skinned.sql).
  t := regexp_substr ('(?is)<title[^>]*>([^<]*)</title>', content, 1);
  if (t is null) return filename;
  t := trim (t);
  -- Plain text, every character reference decoded (&#x27; included):
  -- the card HTML-escapes it and the Subject header RFC 2047-encodes it.
  t := DB.DBA.WEBLOG_HTML_UNESCAPE (t);
  -- Same stored-title repair the weblog itself applies (deploy-weblog-skinned.sql).
  t := DB.DBA.WEBLOG_FIX_MOJIBAKE (t);
  if (t = '') return filename;
  return t;
}
;

-- Return the inner HTML of the first tag in content whose start matches
-- open_needle literally (e.g. '<p class="lede"'), up to close_tag, or NULL
-- if open_needle isn't found or its closing tag never appears. Matching is
-- case-insensitive (content is assumed already lower-cased by the caller
-- for the purpose of locating positions; the returned slice is taken from
-- the ORIGINAL-case text passed in as orig).
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_FIND_TAGGED_TEXT (IN orig VARCHAR, IN lc VARCHAR, IN open_needle VARCHAR, IN close_tag VARCHAR)
{
  declare pos, gtpos, bstart, epos INTEGER;
  declare exit handler for sqlstate '*' { return null; };

  pos := strstr (lc, lower (open_needle));
  if (pos is null) return null;
  gtpos := strstr (subseq (lc, pos), '>');
  if (gtpos is null) return null;
  bstart := pos + gtpos + 1;
  epos := strstr (subseq (lc, bstart), lower (close_tag));
  if (epos is null) return null;
  return subseq (orig, bstart, bstart + epos);
}
;

-- Detect this skill's own interactive-infographic markup (kg-generator /
-- rdf-infographic-skill output): a floating navigation panel. Same marker
-- family validate-harness-contract.py itself checks for ('id="fnav"',
-- 'class="section-nav"', 'id="nav-panel"', an aria-label naming section
-- navigation) -- reused here, not guessed, because it's the one signal this
-- repo's own generators already treat as "this page has chrome/widgets", as
-- opposed to a plain prose post that has none of it.
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_IS_INFOGRAPHIC (IN lc VARCHAR)
{
  declare exit handler for sqlstate '*' { return 0; };
  if (strstr (lc, 'id="fnav"') is not null) return 1;
  if (strstr (lc, 'class="section-nav"') is not null) return 1;
  if (strstr (lc, 'id="nav-panel"') is not null) return 1;
  if (strstr (lc, 'aria-label="section navigation"') is not null) return 1;
  -- Any page with interactive widgets in its body, whichever generator made
  -- it: those four markers belong to one generator family, so pages from
  -- others (tab strips, era explorers, faceted browsers, benchmark
  -- dashboards) were treated as plain articles and their whole <body> --
  -- skip links, nav, Theme buttons, forms -- went into subscriber emails
  -- (seven of ten posts in the 2026-10-14 URIBurner digest). 283 of the
  -- URIBurner weblog's 291 posts carry at least one of these. <svg> is not
  -- one of them: plain articles use it for icons and logos.
  {
    declare head_close INTEGER;
    declare body_lc VARCHAR;
    head_close := strstr (lc, '</head>');
    body_lc := case when head_close is not null then subseq (lc, head_close) else lc end;
    if (strstr (body_lc, '<button') is not null) return 1;
    if (strstr (body_lc, '<nav') is not null) return 1;
    if (strstr (body_lc, '<form') is not null) return 1;
    if (strstr (body_lc, '<input') is not null) return 1;
    if (strstr (body_lc, '<select') is not null) return 1;
    if (strstr (body_lc, '<textarea') is not null) return 1;
    if (strstr (body_lc, '<canvas') is not null) return 1;
    if (strstr (body_lc, '<details') is not null) return 1;
    if (strstr (body_lc, '<iframe') is not null) return 1;
    if (strstr (body_lc, 'role="tablist"') is not null) return 1;
  }
  return 0;
}
;

-- Extract this post's email excerpt for a Substack-style inline email, in
-- one of two shapes selected by content_mode ('auto' | 'snippet' | 'full'):
--
--   snippet -- ONE short, genuinely-authored excerpt, never the whole
--     document. This skill's HTML posts are often full interactive
--     infographics (floating nav, hero badges/stat tiles, KG attribution
--     line, comparison matrices, in-body <style> blocks for section-scoped
--     CSS, accordions) -- inlining the raw <body> pulled all of that UI
--     chrome, and in one case even raw CSS text, into real subscriber
--     emails (caught live 2026-09-22). Only these, in priority order, are
--     ever used as the snippet:
--       1. <p class="lede">    -- this skill's own synopsis/dek convention
--       2. <p class="tagline"> -- the shorter one-line hero tagline some
--          pages use instead of a synopsis section
--       3. the first <p> immediately after the page's <h1> -- covers
--          simpler posts with neither class
--     An empty snippet (title + "Read the full post" link only) is always
--     safer than guessing at body content when none of the three match.
--
--   full -- the inner HTML of <body>...</body>, <script> blocks stripped.
--     Only safe for posts that AREN'T one of this skill's own infographics
--     (Substack's own model: full content inline for a plain article,
--     "read in app" for anything more elaborate) -- 'auto' never chooses
--     this for a page WEBLOG_NEWSLETTER_IS_INFOGRAPHIC flags. The post's
--     OWN <style> block(s) -- both in <head> and any embedded in <body> --
--     are carried along rather than stripped (comments removed, size
--     capped at 65000 chars): a hand-authored substitute stylesheet can
--     never keep up with every widget class this generator family invents,
--     and the real stylesheet already gets it right, :root custom
--     properties included. See WEBLOG_NEWSLETTER_HTML_SHELL for where this
--     gets embedded.
--
--   auto (the default) -- 'snippet' for a detected infographic, 'full'
--     otherwise.
--
-- Either shape's HTML is truncated to max_len characters (0 = no limit) at
-- the last safe tag boundary, with an ellipsis appended. A .md/.txt post
-- has none of this markup and is always escaped and wrapped as
-- preformatted text, regardless of content_mode.
--
-- Returns vector(excerpt_html, extra_css) -- extra_css is '' outside
-- 'full' mode (a snippet or a plain-text post never carries a stylesheet).
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_POST_EXCERPT (IN dav_collection VARCHAR, IN filename VARCHAR, IN max_len INTEGER, IN content_mode VARCHAR)
{
  declare coll, content, lc, frag, effective_mode, extra_css VARCHAR;
  declare h1_close, cutpos, bpos, gtpos, bstart, epos INTEGER;
  declare is_html INTEGER;
  declare exit handler for sqlstate '*' { return vector ('', ''); };

  extra_css := '';
  coll := trim (dav_collection);
  if (subseq (coll, length (coll) - 1) <> '/') coll := coll || '/';
  content := '';
  for (select blob_to_string (subseq (RES_CONTENT, 0, case when length (RES_CONTENT) > 2000000 then 2000000 else length (RES_CONTENT) end)) as _c from WS.WS.SYS_DAV_RES where RES_FULL_PATH = coll || filename) do
  {
    content := _c;
  }
  if (content is null or content = '') return vector ('', '');

  is_html := case when lower (filename) like '%.html' or lower (filename) like '%.htm' then 1 else 0 end;

  if (is_html = 0)
  {
    frag := replace (replace (replace (content, '&', '&amp;'), '<', '&lt;'), '>', '&gt;');
    frag := concat ('<div style="white-space:pre-wrap;font-family:Georgia,serif;line-height:1.6">', frag, '</div>');
  }
  else
  {
    lc := lower (content);
    effective_mode := lower (trim (coalesce (content_mode, 'auto')));
    if (effective_mode <> 'snippet' and effective_mode <> 'full') effective_mode := 'auto';
    if (effective_mode = 'auto')
      effective_mode := case when DB.DBA.WEBLOG_NEWSLETTER_IS_INFOGRAPHIC (lc) = 1 then 'snippet' else 'full' end;

    if (effective_mode = 'full')
    {
      declare head_close, scan_from INTEGER;
      frag := content;
      -- Search for <body only AFTER </head>, not from the start of the
      -- document -- a plain strstr(lc, '<body') can match prose INSIDE
      -- <head> that merely talks about the body element (e.g. a CSS-comment
      -- note reading "...is a direct <body> child..."), landing bstart deep
      -- inside <style> content instead of the real tag (caught live
      -- 2026-09-22 via a raw CSS-comment leak into a real email). </head>
      -- always precedes the real <body> tag in a well-formed document, so
      -- anchoring the search there is far less ambiguous.
      head_close := strstr (lc, '</head>');
      -- Carry the <head>-level stylesheet along BEFORE narrowing frag down
      -- to the <body> region -- this is the post's own design system
      -- (:root custom properties included), not chrome to be discarded.
      extra_css := DB.DBA.WEBLOG_NEWSLETTER_EXTRACT_STYLE_BLOCKS (
        case when head_close is not null then subseq (content, 0, head_close) else content end);
      scan_from := case when head_close is not null then head_close + 7 else 0 end;
      bpos := strstr (subseq (lc, scan_from), '<body');
      if (bpos is not null)
      {
        bpos := bpos + scan_from;
        gtpos := strstr (subseq (lc, bpos), '>');
        if (gtpos is not null)
        {
          bstart := bpos + gtpos + 1;
          epos := strstr (subseq (lc, bstart), '</body');
          if (epos is not null)
            frag := subseq (content, bstart, bstart + epos);
          else
            frag := subseq (content, bstart);
        }
      }
      -- A page can also embed a <style> block directly in <body> (scoped,
      -- section-local CSS) -- capture those too before stripping them out
      -- of the visible fragment.
      extra_css := concat (extra_css, DB.DBA.WEBLOG_NEWSLETTER_EXTRACT_STYLE_BLOCKS (frag));
      extra_css := DB.DBA.WEBLOG_NEWSLETTER_STRIP_BLOCK (extra_css, '/*', '*/');
      if (length (extra_css) > 65000)
        extra_css := concat (subseq (extra_css, 0, 65000), '\n/* truncated */\n');
      frag := DB.DBA.WEBLOG_NEWSLETTER_STRIP_BLOCK (frag, '<script', '</script>');
      frag := DB.DBA.WEBLOG_NEWSLETTER_STRIP_BLOCK (frag, '<style', '</style>');
      -- Trim the floating-nav widget itself (both markup shapes seen in
      -- this skill's own generated infographics) -- it's page-navigation
      -- chrome (jump links, theme/hide/expand buttons) with no meaning
      -- once lifted out of the live page into an email (caught live
      -- 2026-09-22: raw nav links and inert buttons in a real "full" email).
      frag := DB.DBA.WEBLOG_NEWSLETTER_STRIP_ELEMENT (frag, '<div id="fnav"', 'div');
      frag := DB.DBA.WEBLOG_NEWSLETTER_STRIP_ELEMENT (frag, '<nav id="floating-nav"', 'nav');
    }
    else
    {
      -- An empty match counts as no match: some pages ship <p class="lede">
      -- empty and fill it from script, which left '<p></p>' as the email's
      -- excerpt (two VOS vs QLever benchmark posts, 2026-10-14 digest).
      frag := DB.DBA.WEBLOG_NEWSLETTER_FIND_TAGGED_TEXT (content, lc, '<p class="lede"', '</p>');
      if (frag is not null and trim (regexp_replace (frag, '<[^>]*>', '', 1, null)) = '')
        frag := null;
      if (frag is null)
        frag := DB.DBA.WEBLOG_NEWSLETTER_FIND_TAGGED_TEXT (content, lc, '<p class="tagline"', '</p>');
      if (frag is not null and trim (regexp_replace (frag, '<[^>]*>', '', 1, null)) = '')
        frag := null;
      if (frag is null)
      {
        h1_close := strstr (lc, '</h1>');
        if (h1_close is not null)
          frag := DB.DBA.WEBLOG_NEWSLETTER_FIND_TAGGED_TEXT (subseq (content, h1_close + 5), subseq (lc, h1_close + 5), '<p', '</p>');
      }
      if (frag is not null and trim (regexp_replace (frag, '<[^>]*>', '', 1, null)) = '')
        frag := null;
      if (frag is null)
        frag := '';
      else
      {
        -- Defense in depth only -- none of the three lookups above should
        -- ever land on a <script>/<style> block, but a single short
        -- paragraph is cheap to run through the same stripper regardless.
        frag := DB.DBA.WEBLOG_NEWSLETTER_STRIP_BLOCK (frag, '<script', '</script>');
        frag := DB.DBA.WEBLOG_NEWSLETTER_STRIP_BLOCK (frag, '<style', '</style>');
        frag := concat ('<p>', frag, '</p>');
      }
    }
  }

  if (max_len > 0 and length (frag) > max_len)
  {
    cutpos := strrchr (subseq (frag, 0, max_len), '<');
    if (cutpos is not null and cutpos > 0)
      frag := subseq (frag, 0, cutpos);
    else
      frag := subseq (frag, 0, max_len);
    frag := concat (frag, '&hellip;');
    frag := DB.DBA.WEBLOG_NEWSLETTER_CLOSE_OPEN_TAGS (frag);
  }

  return vector (frag, extra_css);
}
;

-- ==========================================================================
-- Email rendering: a newsletter layout in the style Substack sends, built
-- for mail clients rather than browsers -- a centered 600px table layout,
-- inline styles on every element (the post's own stylesheet can't
-- override them), a hidden preview line (preheader), a masthead, title /
-- subtitle / byline, table-based buttons that render in Outlook, and a
-- footer with unsubscribe + optional postal address.
--
-- Every message is multipart/alternative (plain text + HTML), with each
-- part base64-encoded: SMTP limits lines to 998 bytes, and an inlined post
-- body easily exceeds that on a single line.
-- ==========================================================================

-- RFC 2047 encoded-word for a header value containing non-ASCII bytes
-- (e.g. an em dash or accented letter in a post title used as Subject).
CREATE PROCEDURE DB.DBA.WEBLOG_MIME_HEADER_TEXT (IN s VARCHAR)
{
  declare i int;
  if (s is null) return '';
  for (i := 0; i < length (s); i := i + 1)
    if (s[i] > 127)
      return sprintf ('=?UTF-8?B?%s?=', replace (replace (encode_base64 (s), '\r', ''), '\n', ''));
  return s;
}
;

-- Base64 body with CRLF line breaks every 76 characters (RFC 2045).
CREATE PROCEDURE DB.DBA.WEBLOG_MIME_BASE64 (IN s VARCHAR)
{
  declare b64 VARCHAR;
  declare ses any;
  declare i, n int;
  b64 := replace (replace (encode_base64 (coalesce (s, '')), '\r', ''), '\n', '');
  ses := string_output ();
  n := length (b64);
  for (i := 0; i < n; i := i + 76)
  {
    http (subseq (b64, i, case when i + 76 < n then i + 76 else n end), ses);
    http ('\r\n', ses);
  }
  return string_output_string (ses);
}
;

-- A complete message: Date, Subject, the caller's bulk headers
-- (Message-ID, List-*, Reply-To ...), then a multipart/alternative body.
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_MIME_MESSAGE (IN subj VARCHAR, IN bulk_hdrs VARCHAR, IN text_body VARCHAR, IN html_body VARCHAR)
{
  declare boundary VARCHAR;
  boundary := sprintf ('=_weblog_%s', md5 (concat (cast (now () as varchar), cast (rnd (1000000000) as varchar))));
  return concat (
    sprintf ('Date: %s\r\nSubject: %s\r\n', date_rfc1123 (now ()), DB.DBA.WEBLOG_MIME_HEADER_TEXT (subj)),
    coalesce (bulk_hdrs, ''),
    'MIME-Version: 1.0\r\n',
    sprintf ('Content-Type: multipart/alternative; boundary="%s"\r\n\r\n', boundary),
    'This is a multi-part message in MIME format.\r\n\r\n',
    sprintf ('--%s\r\nContent-Type: text/plain; charset=UTF-8\r\nContent-Transfer-Encoding: base64\r\n\r\n', boundary),
    DB.DBA.WEBLOG_MIME_BASE64 (text_body),
    sprintf ('\r\n--%s\r\nContent-Type: text/html; charset=UTF-8\r\nContent-Transfer-Encoding: base64\r\n\r\n', boundary),
    DB.DBA.WEBLOG_MIME_BASE64 (html_body),
    sprintf ('\r\n--%s--\r\n', boundary));
}
;

-- Table-based ("bulletproof") button: renders as a filled button in
-- Outlook, Gmail and Apple Mail alike. url and label are escaped here.
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_BUTTON (IN url VARCHAR, IN label VARCHAR)
{
  return concat (
    '<table role="presentation" cellpadding="0" cellspacing="0" border="0" style="margin:28px auto 8px auto"><tr>',
    '<td align="center" bgcolor="#1f4e79" style="border-radius:6px;background:#1f4e79">',
    '<a href="', DB.DBA.WEBLOG_HTML_ESC_BYTES (url), '" target="_blank" style="display:inline-block;padding:13px 28px;font-family:Helvetica,Arial,sans-serif;font-size:15px;font-weight:bold;line-height:1.2;color:#ffffff;text-decoration:none;border-radius:6px">',
    DB.DBA.WEBLOG_HTML_ESC_BYTES (label), '</a></td></tr></table>');
}
;

-- HTML body for a short transactional message (confirm / activation /
-- unsubscribe notice) from its admin-editable plain-text template: the
-- text is escaped, blank lines become paragraphs, and the line holding the
-- primary link becomes a button (the link stays visible below it as text,
-- for clients that block buttons or readers who want to copy it).
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_TEXT_TO_HTML (IN heading VARCHAR, IN txt VARCHAR, IN button_url VARCHAR, IN button_label VARCHAR, IN link_url VARCHAR := null, IN link_label VARCHAR := null)
{
  declare paras any;
  declare out_html, p, esc_url VARCHAR;
  declare i, button_done int;
  button_done := 0;
  txt := replace (coalesce (txt, ''), '\r\n', '\n');
  paras := split_and_decode (txt, 0, '\0\0\n');
  out_html := concat ('<h1 style="margin:0 0 18px 0;font-family:Georgia,''Times New Roman'',serif;font-size:26px;line-height:1.25;font-weight:bold;color:#111111">',
    DB.DBA.WEBLOG_HTML_ESC_BYTES (heading), '</h1>');
  esc_url := case when button_url is null then null else DB.DBA.WEBLOG_HTML_ESC_BYTES (button_url) end;
  p := '';
  -- Group consecutive non-blank lines into one paragraph.
  for (i := 0; i <= length (paras); i := i + 1)
  {
    declare line VARCHAR;
    line := case when i < length (paras) then trim (paras[i]) else '' end;
    if (line <> '')
    {
      if (button_url is not null and line = button_url)
      {
        if (p <> '')
          out_html := concat (out_html, '<p style="margin:0 0 16px 0;font-family:Helvetica,Arial,sans-serif;font-size:16px;line-height:1.6;color:#333333">', p, '</p>');
        p := '';
        out_html := concat (out_html, DB.DBA.WEBLOG_NEWSLETTER_BUTTON (button_url, button_label),
          '<p style="margin:0 0 20px 0;text-align:center;font-family:Helvetica,Arial,sans-serif;font-size:12px;line-height:1.5;color:#8a8a8a;word-break:break-all">',
          'Or open this link: <a href="', esc_url, '" style="color:#8a8a8a">', esc_url, '</a></p>');
        button_done := 1;
      }
      else if (link_url is not null and strstr (line, link_url) is not null)
        -- A named link (e.g. the weblog URL in the unsubscribe notice) shows
        -- its label, wherever the template puts it in the line.
        p := concat (p, case when p = '' then '' else '<br>' end,
          replace (DB.DBA.WEBLOG_HTML_ESC_BYTES (line), DB.DBA.WEBLOG_HTML_ESC_BYTES (link_url),
            concat ('<a href="', DB.DBA.WEBLOG_HTML_ESC_BYTES (link_url), '" target="_blank" style="color:#1f4e79;font-weight:bold;text-decoration:underline">',
              DB.DBA.WEBLOG_HTML_ESC_BYTES (coalesce (link_label, link_url)), '</a>')));
      else if ((line like 'http://%' or line like 'https://%') and strchr (line, ' ') is null)
        -- Any other bare URL line (e.g. an unsubscribe link) becomes a link.
        p := concat (p, case when p = '' then '' else '<br>' end, '<a href="', DB.DBA.WEBLOG_HTML_ESC_BYTES (line),
          '" style="color:#1f4e79;word-break:break-all">', DB.DBA.WEBLOG_HTML_ESC_BYTES (line), '</a>');
      else
        p := concat (p, case when p = '' then '' else '<br>' end, DB.DBA.WEBLOG_HTML_ESC_BYTES (line));
    }
    else if (p <> '')
    {
      out_html := concat (out_html, '<p style="margin:0 0 16px 0;font-family:Helvetica,Arial,sans-serif;font-size:16px;line-height:1.6;color:#333333">', p, '</p>');
      p := '';
    }
  }
  -- An admin-edited template may not put the link on a line of its own;
  -- the button still goes at the end so the action is never missing.
  if (button_url is not null and button_done = 0)
    out_html := concat (out_html, DB.DBA.WEBLOG_NEWSLETTER_BUTTON (button_url, button_label));
  return out_html;
}
;

-- Close every element a truncated HTML fragment leaves open. The digest
-- cuts each post body at a length limit (on a tag boundary), which can
-- leave e.g. a display:none container open -- and then everything after
-- it in the email (later posts, the footer with Unsubscribe) is hidden
-- too (caught locally 2026-09-25 with a comparison-table view). Also
-- terminates an unclosed comment and drops a trailing partial tag.
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_CLOSE_OPEN_TAGS (IN frag VARCHAR)
{
  declare lc, tag, tname, closing VARCHAR;
  declare stack, voids any;
  declare i, p, gt, e, k, guard int;
  if (frag is null or frag = '') return frag;
  voids := vector ('area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', 'param', 'source', 'track', 'wbr');
  stack := vector ();
  lc := lower (frag);
  i := 0;
  guard := 0;
  while (guard < 100000)
  {
    guard := guard + 1;
    p := strstr (subseq (lc, i), '<');
    if (p is null) goto done;
    p := p + i;
    if (subseq (lc, p, case when p + 4 < length (lc) then p + 4 else length (lc) end) = '<!--')
    {
      e := strstr (subseq (lc, p + 4), '-->');
      if (e is null)
      {
        frag := concat (frag, '-->');
        goto done;
      }
      i := p + 4 + e + 3;
    }
    else
    {
      gt := strstr (subseq (lc, p), '>');
      if (gt is null)
      {
        -- A tag cut in half: drop it.
        frag := subseq (frag, 0, p);
        goto done;
      }
      tag := subseq (lc, p + 1, p + gt);
      if (subseq (tag, 0, 1) = '/')
      {
        tname := regexp_substr ('^[a-z0-9]+', subseq (tag, 1), 0);
        -- Pop back to the matching open element, if there is one.
        for (k := length (stack) - 1; k >= 0; k := k - 1)
          if (stack[k] = tname)
          {
            stack := subseq (stack, 0, k);
            k := -1;
          }
      }
      else if (subseq (tag, 0, 1) <> '!' and subseq (tag, 0, 1) <> '?')
      {
        tname := regexp_substr ('^[a-z0-9]+', tag, 0);
        if (tname is not null and position (tname, voids) = 0 and subseq (trim (tag), length (trim (tag)) - 1) <> '/')
          stack := vector_concat (stack, vector (tname));
      }
      i := p + gt + 1;
    }
  }
done:
  closing := '';
  for (k := length (stack) - 1; k >= 0; k := k - 1)
    closing := concat (closing, '</', stack[k], '>');
  return concat (frag, closing);
}
;

-- Subtitle and reading time for one post. The subtitle is the page's own
-- <meta name="description"> (or og:description), returned both as safe
-- HTML and as plain text; reading time is visible words / 230, min 1.
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_POST_META (IN dav_collection VARCHAR, IN filename VARCHAR)
{
  declare coll, content, lc, head, tag, val, txt VARCHAR;
  declare p, s, e, c, words int;
  declare exit handler for sqlstate '*' { return vector ('', '', 0); };
  coll := trim (dav_collection);
  if (subseq (coll, length (coll) - 1) <> '/') coll := coll || '/';
  content := '';
  for (select blob_to_string (subseq (RES_CONTENT, 0, case when length (RES_CONTENT) > 2000000 then 2000000 else length (RES_CONTENT) end)) as _c from WS.WS.SYS_DAV_RES where RES_FULL_PATH = coll || filename) do
  {
    content := _c;
  }
  if (content is null or content = '') return vector ('', '', 0);
  lc := lower (content);
  val := '';
  p := strstr (lc, 'name="description"');
  if (p is null) p := strstr (lc, 'property="og:description"');
  if (p is not null)
  {
    s := strrchr (subseq (lc, 0, p), '<');
    e := strstr (subseq (lc, p), '>');
    if (s is not null and e is not null)
    {
      tag := subseq (content, s, p + e);
      c := strstr (lower (tag), 'content="');
      if (c is not null)
      {
        e := strstr (subseq (tag, c + 9), '"');
        if (e is not null) val := DB.DBA.WEBLOG_HTML_UNESCAPE (trim (subseq (tag, c + 9, c + 9 + e)));
      }
    }
  }
  -- Reading time from the visible text only.
  txt := content;
  p := strstr (lc, '<body');
  if (p is not null) txt := subseq (content, p);
  txt := DB.DBA.WEBLOG_NEWSLETTER_STRIP_BLOCK (txt, '<script', '</script>');
  txt := DB.DBA.WEBLOG_NEWSLETTER_STRIP_BLOCK (txt, '<style', '</style>');
  txt := regexp_replace (txt, '<[^>]*>', ' ', 1, null);
  txt := regexp_replace (txt, '[ \t\r\n]+', ' ', 1, null);
  words := length (txt) - length (replace (txt, ' ', ''));
  return vector (DB.DBA.WEBLOG_HTML_ESC_BYTES (val), val, case when words < 230 then 1 else words / 230 end);
}
;

-- One post, laid out like a Substack issue: linked title, subtitle, a
-- byline row (publication, date, reading time) between hairlines, a
-- "Read online" link, the post body, then a button to the full post.
-- title_html / subtitle_html must already be HTML-safe; byline is plain
-- text and is escaped here.
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_POST_CARD (IN title_html VARCHAR, IN url VARCHAR, IN excerpt_html VARCHAR, IN subtitle_html VARCHAR := '', IN byline VARCHAR := '')
{
  declare esc_url VARCHAR;
  esc_url := DB.DBA.WEBLOG_HTML_ESC_BYTES (url);
  return concat (
    '<div style="margin:0 0 8px 0">',
    '<h1 class="wl-title" style="margin:0 0 10px 0;font-family:Georgia,''Times New Roman'',serif;font-size:32px;line-height:1.2;font-weight:bold;color:#111111">',
    '<a href="', esc_url, '" target="_blank" style="color:#111111;text-decoration:none">', title_html, '</a></h1>',
    case when coalesce (subtitle_html, '') = '' then '' else concat (
      '<p style="margin:0 0 20px 0;font-family:Helvetica,Arial,sans-serif;font-size:18px;line-height:1.45;color:#6b6b6b">', subtitle_html, '</p>') end,
    '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="border-top:1px solid #e6e6e6;border-bottom:1px solid #e6e6e6;margin:0 0 26px 0"><tr>',
    '<td style="padding:11px 0;font-family:Helvetica,Arial,sans-serif;font-size:13px;line-height:1.4;color:#6b6b6b">', DB.DBA.WEBLOG_HTML_ESC_BYTES (coalesce (byline, '')), '</td>',
    '<td align="right" style="padding:11px 0;font-family:Helvetica,Arial,sans-serif;font-size:13px;line-height:1.4;white-space:nowrap">',
    '<a href="', esc_url, '" target="_blank" style="color:#1f4e79;text-decoration:none;font-weight:bold">Read online</a></td>',
    '</tr></table>',
    '<div class="wl-body" style="font-family:Georgia,''Times New Roman'',serif;font-size:17px;line-height:1.7;color:#222222">',
    -- In full-content mode the post body starts with its own <h1>, which
    -- would repeat the title directly above it.
    DB.DBA.WEBLOG_NEWSLETTER_STRIP_ELEMENT (coalesce (excerpt_html, ''), '<h1', 'h1'), '</div>',
    DB.DBA.WEBLOG_NEWSLETTER_BUTTON (url, 'Read the full post'),
    '</div>');
}
;

-- Divider between posts in a digest.
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_POST_DIVIDER ()
{
  return '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="margin:30px 0 34px 0"><tr><td style="border-top:1px solid #e6e6e6;font-size:0;line-height:0">&nbsp;</td></tr></table>';
}
;

-- The outer email document. kicker is the <title> and the preview-line
-- fallback; from_name is the masthead (linked to site_url when given);
-- extra_css is a post's own stylesheet (full-content mode), which inline
-- styles here always outrank. unsub_url / postal_address are optional.
CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_HTML_SHELL (IN kicker VARCHAR, IN body_html VARCHAR, IN from_name VARCHAR, IN unsub_url VARCHAR, IN extra_css VARCHAR := '', IN preheader VARCHAR := '', IN site_url VARCHAR := null, IN postal_address VARCHAR := null, IN coll VARCHAR := null)
{
  declare pub, masthead, footer_links, logo_url, logo_html VARCHAR;
  pub := DB.DBA.WEBLOG_HTML_ESC_BYTES (coalesce (from_name, ''));
  if (site_url is not null and trim (site_url) <> '')
    masthead := concat ('<a href="', DB.DBA.WEBLOG_HTML_ESC_BYTES (site_url), '" target="_blank" style="color:#111111;text-decoration:none">', pub, '</a>');
  else
    masthead := pub;
  footer_links := '';
  if (unsub_url is not null and trim (unsub_url) <> '')
    footer_links := concat ('<a href="', DB.DBA.WEBLOG_HTML_ESC_BYTES (unsub_url), '" target="_blank" style="color:#8a8a8a;text-decoration:underline">Unsubscribe</a>');
  if (site_url is not null and trim (site_url) <> '')
    footer_links := concat (footer_links, case when footer_links = '' then '' else ' &nbsp;&middot;&nbsp; ' end,
      '<a href="', DB.DBA.WEBLOG_HTML_ESC_BYTES (site_url), '" target="_blank" style="color:#8a8a8a;text-decoration:underline">Visit the weblog</a>');
  if (coalesce (preheader, '') = '') preheader := coalesce (kicker, '');
  -- Logo above the masthead, on every email. weblog:emailLogoUrl (Email
  -- Server Config > Logo image URL): blank = OpenLink's logo, 'none' = no
  -- logo, else that image. A raster image (PNG/JPEG/GIF): Gmail and
  -- Outlook do not render SVG in email, which is why the default is the
  -- PNG openlinksw.com itself publishes (200x80, transparent background,
  -- verified 2026-09-28), not its SVG header logo. Built from parts: a
  -- literal https://host path in a file isql loads can trigger its macro
  -- substitution.
  logo_url := concat ('https:', '//', 'www.openlinksw.com/images/oplogo_std_200x80.png');
  if (coll is not null)
  {
    declare configured VARCHAR;
    configured := trim (DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:emailLogoUrl', ''));
    if (lower (configured) = 'none') logo_url := '';
    else if (configured <> '') logo_url := configured;
  }
  logo_html := '';
  if (logo_url <> '')
  {
    logo_html := concat ('<img src="', DB.DBA.WEBLOG_HTML_ESC_BYTES (logo_url), '" width="160" alt="', pub,
      '" style="display:block;margin:0 auto;border:0;outline:none;text-decoration:none;width:160px;max-width:160px;height:auto">');
    if (site_url is not null and trim (site_url) <> '')
      logo_html := concat ('<a href="', DB.DBA.WEBLOG_HTML_ESC_BYTES (site_url), '" target="_blank" style="text-decoration:none">', logo_html, '</a>');
    logo_html := concat ('<tr><td align="center" style="padding:0 0 12px 0">', logo_html, '</td></tr>');
  }
  return concat (
    '<!DOCTYPE html><html lang="en"><head><meta charset="UTF-8">',
    '<meta name="viewport" content="width=device-width,initial-scale=1">',
    '<meta name="x-apple-disable-message-reformatting">',
    '<meta name="color-scheme" content="light"><meta name="supported-color-schemes" content="light">',
    '<title>', DB.DBA.WEBLOG_HTML_ESC_BYTES (coalesce (kicker, '')), '</title>',
    '<style>', coalesce (extra_css, ''), '</style>',
    -- This generator family uses a scroll-triggered reveal-on-scroll
    -- pattern (an IntersectionObserver flips a "visible" class) for the
    -- synopsis deck, HowTo steps, FAQ items, and some whole sections --
    -- CSS classes like .anim-fade / .fade-in start at opacity:0 and rely
    -- on that JS to ever reach opacity:1. Email has no JS, so carrying the
    -- stylesheet along verbatim left entire sections permanently invisible
    -- (caught live 2026-09-22). This forces the post-reveal end state.
    '<style>.anim-fade,.fade-in{opacity:1 !important;transform:none !important}</style>',
    -- Bare <code> gets no styling from the generator's own stylesheets,
    -- so a dense technical sentence reads as one wall of text (flagged
    -- live 2026-09-23); a small monospace chip makes identifiers scannable.
    '<style>code{font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;font-size:0.88em;background:#f4f4f4;border:1px solid #e2e2e2;border-radius:4px;padding:1px 5px}',
    '.wl-body{overflow-wrap:anywhere;word-break:break-word}.wl-body img,.wl-body svg,.wl-body table,.wl-body video{max-width:100% !important;height:auto !important}.wl-body pre{white-space:pre-wrap !important}',
    '@media (max-width:620px){.wl-card{padding:28px 20px !important}.wl-title{font-size:26px !important}.wl-body{font-size:16px !important}}</style>',
    '</head>',
    '<body style="margin:0;padding:0;background:#f5f5f3;-webkit-text-size-adjust:100%">',
    -- Preview line shown next to the subject in the inbox; the trailing
    -- zero-width filler keeps body text from spilling into the preview.
    '<div style="display:none;max-height:0;overflow:hidden;mso-hide:all;font-size:1px;line-height:1px;color:#f5f5f3;opacity:0">',
    DB.DBA.WEBLOG_HTML_ESC_BYTES (preheader), repeat ('&#8199;&#65279;&#847; ', 60), '</div>',
    '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" bgcolor="#f5f5f3" style="background:#f5f5f3"><tr><td align="center" style="padding:28px 12px 36px 12px">',
    '<table role="presentation" width="600" cellpadding="0" cellspacing="0" border="0" style="width:100%;max-width:600px;table-layout:fixed">',
    logo_html,
    '<tr><td align="center" style="padding:0 0 18px 0;font-family:Georgia,''Times New Roman'',serif;font-size:19px;line-height:1.3;font-weight:bold;color:#111111">', masthead, '</td></tr>',
    '<tr><td class="wl-card" bgcolor="#ffffff" style="background:#ffffff;border:1px solid #e8e8e4;border-radius:8px;padding:40px 44px">', coalesce (body_html, ''), '</td></tr>',
    '<tr><td align="center" style="padding:26px 24px 0 24px;font-family:Helvetica,Arial,sans-serif;font-size:12px;line-height:1.6;color:#8a8a8a">',
    -- The masthead names the weblog once; the footer does not repeat it.
    'You&#39;re receiving this because you subscribed to this weblog.',
    case when footer_links = '' then '' else concat ('<br>', footer_links) end,
    case when coalesce (trim (postal_address), '') = '' then '' else concat ('<br>', DB.DBA.WEBLOG_HTML_ESC_BYTES (trim (postal_address))) end,
    '</td></tr>',
    '</table></td></tr></table></body></html>');
}
;

-- Send new-post notifications to confirmed subscribers, in one of two
-- modalities selected by weblog:newsletterMode ('digest', the default, or
-- 'immediate'):
--   digest    -- one email per subscriber, bundling every post published
--               since the newest WS_LAST_SENT_AT across that collection's
--               subscribers. Intended for a long polling interval (the
--               default schedule is weekly).
--   immediate -- one SEPARATE email per subscriber PER new post, so each
--               post goes out the same day it is found rather than waiting
--               to be bundled. This is still schedule-driven (Virtuoso has
--               no native "on WebDAV PUT" hook to fire from), so
--               "immediate" in practice means "as soon as the next
--               scheduled check runs" -- pair it with a short interval
--               (minutes, not days) via WEBLOG_NEWSLETTER_SCHEDULE_DIGEST
--               for same-day delivery.
-- Either mode skips silently (returns a status string, does not signal)
-- when there is nothing new, so the scheduled job can fire on a fixed
-- interval without emailing anything empty.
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

CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_SEND_DIGEST (IN dav_collection VARCHAR)
{
  declare coll, mode, content_mode, from_addr, from_name, public_route, base_url, smtp_server VARCHAR;
  declare since_ts DATETIME;
  declare sent_count, failed_count, item_count INTEGER;
  declare posts, post_cards any;
  declare digest_body_html, digest_extra_css VARCHAR;
  declare i, stop_at, max_posts, omitted INTEGER;
  declare digest_text, digest_preheader, site_url, postal_address, sep VARCHAR;
  declare months any;

  coll := trim (dav_collection);
  if (subseq (coll, length (coll) - 1) <> '/') coll := coll || '/';
  mode := lower (DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterMode', 'digest'));
  if (mode <> 'immediate') mode := 'digest';
  -- 'auto' (the default) chooses per-post between a short snippet (for this
  -- skill's own interactive infographics) and the full body (for a plain
  -- prose post) -- see WEBLOG_NEWSLETTER_POST_EXCERPT. 'snippet' or 'full'
  -- overrides that per-post detection for every post in this collection.
  content_mode := lower (trim (DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterContentMode', 'auto')));
  if (content_mode <> 'snippet' and content_mode <> 'full') content_mode := 'auto';

  since_ts := (select max (WS_LAST_SENT_AT) from DB.DBA.WEBLOG_SUBSCRIBER where WS_DAV_COLLECTION = coll);
  if (since_ts is null) since_ts := stringdate ('2000-01-01');

  -- Oldest first, so "immediate" mode's separate emails arrive in
  -- publication order rather than newest-first.
  posts := vector ();
  for (select RES_NAME as _name, RES_MOD_TIME as _mod, RES_ID as _id
         from WS.WS.SYS_DAV_RES
        -- Only HTML posts directly in the weblog folder: not files in a
        -- post's asset subfolders (catalog-v1.html, DATA.md and site.html
        -- from a HackerTube collection went out in the 2026-11-04 URIBurner
        -- digest with links to nowhere), and not Markdown files.
        where RES_FULL_PATH like coll || '%.html'
          and RES_FULL_PATH = coll || RES_NAME
          and RES_NAME not like '._%'
          and RES_NAME <> 'index.vsp'
          and RES_NAME <> 'dashboard.html'
          ) do
  {
    -- "New" means published since the last send, not merely re-uploaded.
    declare pub datetime;
    pub := DB.DBA.WEBLOG_POST_DATE (coll || _name, _id, _mod);
    if (pub > since_ts)
      posts := vector_concat (posts, vector (concat (datestring (pub), '|', _name), vector (_name, pub)));
  }
  -- posts holds (sort key, row) pairs: sort oldest first, then keep the rows.
  {
    declare by_date any;
    declare k int;
    gvector_sort (posts, 2, 0, 1);
    by_date := make_array (length (posts) / 2, 'any');
    for (k := 0; k < length (by_date); k := k + 1)
      by_date[k] := posts[k * 2 + 1];
    posts := by_date;
  }
  item_count := length (posts);

  if (item_count = 0)
    return 'No new posts since the last check -- nothing sent.';

  -- A digest must stay a digest. With no earlier send on record (a fresh
  -- install, or subscribers who have never been mailed) since_ts is the year
  -- 2000 and EVERY post in the collection is "new" -- one real run packed 359
  -- posts into a 2.8 MB message that no mail client could render. Keep the
  -- newest max_posts only; the rest are summarised as a count plus a link,
  -- and WS_LAST_SENT_AT then moves past them so they are not re-sent.
  max_posts := 10;
  omitted := 0;
  if (length (posts) > max_posts)
  {
    omitted := length (posts) - max_posts;
    posts := subseq (posts, omitted);
    item_count := length (posts);
  }

  from_name := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterFromName', 'Weblog Newsletter');
  from_addr := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterFromAddress', 'noreply@localhost');
  public_route := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:publicRoute', coll);

  -- Every link in the email (post title, unsubscribe) must be absolute and
  -- grounded in the blog's real public domain -- a relative link like
  -- "/weblog-test/?post=..." does not resolve inside a mail client. This is
  -- the same property index.vsp's own confirm-link path already relies on;
  -- there is no safe default to fabricate here, so bail out with a clear
  -- reason rather than sending broken links.
  base_url := trim (DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterConfirmBaseUrl', ''));
  if (base_url = '')
    return sprintf ('%d new post(s) to send, but weblog:newsletterConfirmBaseUrl is not set -- cannot build absolute post links for an email, nothing sent.', item_count);
  if (subseq (base_url, length (base_url) - 1) = '/') base_url := subseq (base_url, 0, length (base_url) - 1);

  smtp_server := DB.DBA.WEBLOG_NEWSLETTER_RESOLVE_SMTP (coll);
  if (smtp_server is null or trim (smtp_server) = '')
    return sprintf ('%d new post(s) to send, but no mail server is configured (weblog:newsletterSmtpServer / server DefaultMailServer) -- nothing sent.', item_count);

  -- Render every post's card ONCE (title, absolute URL, inlined content),
  -- outside the subscriber loop -- the post content itself doesn't vary by
  -- subscriber, only the per-subscriber unsubscribe link does.
  site_url := concat (base_url, public_route);
  postal_address := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterPostalAddress', '');
  months := vector ('Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec');
  sep := concat (' ', chr (194), chr (183), ' ');
  post_cards := vector ();
  -- Optional intro paragraph before the post cards -- empty by default
  -- (weblog:emailIntroDigest unset), so an un-customized digest looks
  -- exactly as it always has. The per-post cards themselves are generated
  -- code, not template-editable -- too complex/fragile to safely expose as
  -- admin-editable text without risking a malformed digest.
  digest_body_html := DB.DBA.WEBLOG_RENDER_EMAIL_TEMPLATE (coll, 'weblog:emailIntroDigest', '',
    vector ('{{WEBLOG_TITLE}}', from_name, '{{POST_COUNT}}', cast (item_count as varchar)));
  digest_extra_css := '';
  digest_text := trim (regexp_replace (digest_body_html, '<[^>]*>', '', 1, null));
  if (digest_text <> '') digest_text := concat (digest_text, '\r\n\r\n');
  digest_preheader := '';
  stop_at := length (posts);
  for (i := 0; i < stop_at; i := i + 1)
  {
    declare pname, title, url, excerpt, card, post_css, byline, txt_part VARCHAR;
    declare excerpt_result, meta, pmod any;
    pname := aref (aref (posts, i), 0);
    pmod := aref (aref (posts, i), 1);
    title := DB.DBA.WEBLOG_NEWSLETTER_POST_TITLE (coll, pname);
    url := sprintf ('%s%s?post=%U', base_url, public_route, pname);
    -- Immediate mode sends one post per email, so it can afford a longer
    -- inlined excerpt than a digest bundling several posts in one message.
    excerpt_result := DB.DBA.WEBLOG_NEWSLETTER_POST_EXCERPT (coll, pname, case when mode = 'immediate' then 20000 else 8000 end, content_mode);
    excerpt := aref (excerpt_result, 0);
    post_css := aref (excerpt_result, 1);
    -- Subtitle (the page's meta description) and reading time.
    meta := DB.DBA.WEBLOG_NEWSLETTER_POST_META (coll, pname);
    -- Date and reading time only: the masthead names the weblog once, not
    -- again on every post in a digest.
    byline := concat (sprintf ('%s %d, %d', months[month (pmod) - 1], dayofmonth (pmod), year (pmod)),
      sep, sprintf ('%d min read', meta[2]));
    card := DB.DBA.WEBLOG_NEWSLETTER_POST_CARD (DB.DBA.WEBLOG_HTML_ESC_BYTES (title), url, excerpt, meta[0], byline);
    -- Plain-text alternative for this post.
    txt_part := concat (title, '\r\n', case when meta[1] <> '' then concat (meta[1], '\r\n') else '' end,
      byline, '\r\n\r\nRead it online: ', url, '\r\n');
    -- Gmail clips a message past about 102 KB and hides everything after the
    -- cut, including the unsubscribe link -- stop adding cards well before that.
    if (mode <> 'immediate' and i > 0 and length (digest_body_html) + length (card) > 85000)
    {
      omitted := omitted + (stop_at - i);
      stop_at := i;
      item_count := i;
    }
    else
    {
      post_cards := vector_concat (post_cards, vector (vector (title, card, post_css, txt_part, meta[1])));
      if (i > 0)
      {
        digest_body_html := concat (digest_body_html, DB.DBA.WEBLOG_NEWSLETTER_POST_DIVIDER ());
        digest_text := concat (digest_text, '\r\n----------\r\n\r\n');
        digest_preheader := concat (digest_preheader, sep);
      }
      digest_body_html := concat (digest_body_html, card);
      digest_text := concat (digest_text, txt_part);
      digest_preheader := concat (digest_preheader, title);
      -- One post's stylesheet (its body/*/:root rules) would restyle the whole
      -- message and every other post in it, so only a single-post digest
      -- carries it.
      if (length (posts) = 1)
        digest_extra_css := concat (digest_extra_css, post_css);
    }
  }
  if (omitted > 0)
  {
    digest_body_html := concat (digest_body_html, DB.DBA.WEBLOG_NEWSLETTER_POST_DIVIDER (),
      '<p style="margin:0;font-family:Helvetica,Arial,sans-serif;font-size:15px;line-height:1.6;color:#555555">',
      cast (omitted as varchar), ' older post(s) are not shown here. <a href="', DB.DBA.WEBLOG_HTML_ESC_BYTES (site_url),
      '" target="_blank" style="color:#1f4e79">Browse them on the weblog</a>.</p>');
    digest_text := concat (digest_text, '\r\n----------\r\n\r\n', cast (omitted as varchar),
      ' older post(s) are not shown here: ', site_url, '\r\n');
  }

  sent_count := 0;
  failed_count := 0;
  for (select WS_TOKEN as _tok, WS_EMAIL as _email from DB.DBA.WEBLOG_SUBSCRIBER
        where WS_DAV_COLLECTION = coll and WS_STATUS = 'confirmed') do
  {
    declare subscriber_ok int;
    declare unsub_url, text_footer VARCHAR;
    unsub_url := sprintf ('%s%s?nl_action=unsubscribe&token=%s', base_url, public_route, _tok);
    text_footer := concat ('\r\n--\r\nYou''re receiving this because you subscribed to ', from_name, '.\r\n',
      'Unsubscribe: ', unsub_url, '\r\n',
      case when trim (postal_address) = '' then '' else concat (trim (postal_address), '\r\n') end);
    subscriber_ok := 1;

    if (mode = 'immediate')
    {
      for (i := 0; i < length (post_cards) and subscriber_ok = 1; i := i + 1)
      {
        declare title, card, post_css, body_html, subj, msg, bulk_hdrs, preheader VARCHAR;
        title := aref (aref (post_cards, i), 0);
        card := aref (aref (post_cards, i), 1);
        post_css := aref (aref (post_cards, i), 2);
        preheader := aref (aref (post_cards, i), 4);
        if (preheader = '') preheader := title;
        body_html := DB.DBA.WEBLOG_NEWSLETTER_HTML_SHELL (title, card, from_name, unsub_url, post_css, preheader, site_url, postal_address, coll);
        subj := DB.DBA.WEBLOG_RENDER_EMAIL_TEMPLATE (coll, 'weblog:emailSubjectImmediate',
          '{{WEBLOG_TITLE}}: {{POST_TITLE}}', vector ('{{WEBLOG_TITLE}}', from_name, '{{POST_TITLE}}', title));
        bulk_hdrs := DB.DBA.WEBLOG_NEWSLETTER_BULK_HEADERS (coll, from_addr, from_name, _email, unsub_url);
        msg := DB.DBA.WEBLOG_NEWSLETTER_MIME_MESSAGE (subj, bulk_hdrs,
          concat (aref (aref (post_cards, i), 3), text_footer), body_html);
        {
          -- One post''s send failing must not silently mark the others as
          -- delivered -- treat the whole per-subscriber batch as retryable.
          declare exit handler for sqlstate '*' { subscriber_ok := 0; };
          smtp_send (smtp_server, DB.DBA.WEBLOG_NEWSLETTER_ENVELOPE_FROM (coll, from_name, from_addr), _email, msg);
        }
      }
    }
    else
    {
      declare body_html, subj, msg, bulk_hdrs VARCHAR;
      subj := DB.DBA.WEBLOG_RENDER_EMAIL_TEMPLATE (coll, 'weblog:emailSubjectDigest',
        '{{WEBLOG_TITLE}}: new posts this week', vector ('{{WEBLOG_TITLE}}', from_name, '{{POST_COUNT}}', cast (item_count as varchar)));
      body_html := DB.DBA.WEBLOG_NEWSLETTER_HTML_SHELL (subj, digest_body_html, from_name, unsub_url, digest_extra_css, digest_preheader, site_url, postal_address, coll);
      bulk_hdrs := DB.DBA.WEBLOG_NEWSLETTER_BULK_HEADERS (coll, from_addr, from_name, _email, unsub_url);
      msg := DB.DBA.WEBLOG_NEWSLETTER_MIME_MESSAGE (subj, bulk_hdrs, concat (digest_text, text_footer), body_html);
      {
        declare exit handler for sqlstate '*' { subscriber_ok := 0; };
        smtp_send (smtp_server, DB.DBA.WEBLOG_NEWSLETTER_ENVELOPE_FROM (coll, from_name, from_addr), _email, msg);
      }
    }

    if (subscriber_ok = 1)
    {
      -- One subscriber's unreachable mailbox/relay hiccup must not abort
      -- the whole batch, and a failed send must not update WS_LAST_SENT_AT
      -- so the next scheduled run retries it.
      update DB.DBA.WEBLOG_SUBSCRIBER set WS_LAST_SENT_AT = now () where WS_TOKEN = _tok;
      sent_count := sent_count + 1;
    }
    else
      failed_count := failed_count + 1;
  }

  if (failed_count > 0)
    DB.DBA.WEBLOG_NEWSLETTER_NOTIFY_ADMIN (coll, 'digest send had failures',
      sprintf ('%d of %d confirmed subscriber(s) could not be sent this batch (covering %d new post(s)); they will be retried on the next scheduled run.', failed_count, sent_count + failed_count, item_count));

  return sprintf ('%s: sent to %d confirmed subscriber(s) (%d failed, will retry next run) covering %d new post(s)%s.', mode, sent_count, failed_count, item_count,
    case when omitted > 0 then sprintf (' plus %d older one(s) summarised as a link', omitted) else '' end);
}
;

CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_SCHEDULE_DIGEST
  (
    IN event_name VARCHAR,
    IN dav_collection VARCHAR,
    IN interval_minutes INTEGER := 10080
  )
{
  declare sql_text VARCHAR;

  if (event_name is null or trim (event_name) = '')
    SIGNAL ('22023', 'event_name is required');
  if (interval_minutes is null or interval_minutes < 1)
    interval_minutes := 10080;
  if (strstr (dav_collection, chr (39)) is not null)
    SIGNAL ('22023', 'dav_collection must not contain single quote');

  sql_text := sprintf ('DB.DBA.WEBLOG_NEWSLETTER_SEND_DIGEST (''%s'')', dav_collection);

  INSERT REPLACING DB.DBA.SYS_SCHEDULED_EVENT (SE_NAME, SE_START, SE_INTERVAL, SE_SQL)
  VALUES (event_name, now (), interval_minutes, sql_text);

  return sprintf ('{"ok":true,"event":"%V","interval_minutes":%d,"sql":"%V"}', event_name, interval_minutes, sql_text);
}
;

CREATE PROCEDURE DB.DBA.WEBLOG_NEWSLETTER_UNSCHEDULE_DIGEST (IN event_name VARCHAR)
{
  DELETE FROM DB.DBA.SYS_SCHEDULED_EVENT WHERE SE_NAME = event_name;
  return sprintf ('{"ok":true,"event":"%V","removed":true}', event_name);
}
;

-- Regenerate the static dashboard.html a Digest-auth-protected admin route
-- serves (see deploy-weblog-skinned.sql''s admin_route VHOST -- a live .vsp
-- under those same restrictive permissions serves raw source instead of
-- executing, so the dashboard is static content refreshed on a schedule
-- rather than computed per request). weblog:adminDavUser (default 'dba')
-- names the Virtuoso account whose own DAV group is granted read access;
-- only requests that Digest-authenticate as that account (or another
-- account sharing its DAV group) can retrieve the page.
-- ==========================================================================
-- Dashboard "Trends & Analytics" panel (step 1: data already on hand).
-- Everything here is derived from WEBLOG_SUBSCRIBER timestamps and the
-- collection's posts (RES_MOD_TIME + schema:category) -- no new tables, no
-- view/open/click tracking. Charts are inline SVG styled by the dashboard's
-- own theme tokens (--accent, --border, --muted), so light/dark and the
-- manual theme switch apply to them with no extra code; each chart has
-- one series on one axis, a per-week hover tooltip (<title>), and the same
-- numbers are available as a table under "Weekly data".
-- ==========================================================================

-- HTML-escape a string while keeping its raw UTF-8 bytes. Used instead
-- of sprintf('%V', ...) here because %V's handling of non-ASCII depends on
-- the calling context (verified 2026-09-25): outside an HTTP request it
-- passes narrow UTF-8 through but writes a WIDE string's U+0080-U+00FF as
-- single Latin-1 bytes; inside one (the admin action route) it does the
-- reverse and re-encodes narrow bytes. The dashboard is refreshed from
-- both, so its labels are escaped here and emitted with %s.
CREATE PROCEDURE DB.DBA.WEBLOG_HTML_ESC_BYTES (IN s ANY)
{
  if (s is null) return '';
  if (iswidestring (s)) s := charset_recode (s, '_WIDE_', 'UTF-8');
  if (not isstring (s)) s := cast (s as varchar);
  s := replace (s, '&', '&amp;');
  s := replace (s, '<', '&lt;');
  s := replace (s, '>', '&gt;');
  s := replace (s, '"', '&quot;');
  s := replace (s, '''', '&#39;');
  return s;
}
;

-- One bar with 4px rounded top corners and a flat baseline end.
CREATE PROCEDURE DB.DBA.WEBLOG_SVG_BAR_PATH (IN x DOUBLE PRECISION, IN y DOUBLE PRECISION, IN w DOUBLE PRECISION, IN h DOUBLE PRECISION)
{
  declare r DOUBLE PRECISION;
  r := 4.0;
  if (r > w / 2) r := w / 2;
  if (r > h) r := h;
  return sprintf ('M%.1f,%.1f V%.1f Q%.1f,%.1f %.1f,%.1f H%.1f Q%.1f,%.1f %.1f,%.1f V%.1f Z',
    x, y + h, y + r, x, y, x + r, y, x + w - r, x + w, y, x + w, y + r, y + h);
}
;

-- A single-series weekly chart: kind = 'bar' or 'line'. vals and
-- week_starts are equal-length vectors; unit is the tooltip noun.
CREATE PROCEDURE DB.DBA.WEBLOG_DASHBOARD_CHART (IN kind VARCHAR, IN vals ANY, IN week_starts ANY, IN title VARCHAR, IN unit VARCHAR)
{
  declare n, i, v, maxv, ymax, g int;
  declare x0, y0, ph, pw, slot, bw, x, y, h, cx, cy DOUBLE PRECISION;
  declare svg, pts, months, ws any;
  months := vector ('Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec');
  n := length (vals);
  maxv := 0;
  for (i := 0; i < n; i := i + 1)
    if (vals[i] > maxv) maxv := vals[i];
  -- Even ceiling so the midline tick is a whole number.
  ymax := maxv;
  if (ymax < 2) ymax := 2;
  if (mod (ymax, 2) = 1) ymax := ymax + 1;
  x0 := 34.0;
  y0 := 170.0;
  ph := 150.0;
  pw := 598.0;
  slot := pw / n;

  svg := sprintf ('<svg class="chart" viewBox="0 0 640 196" role="img" aria-label="%V">', title);
  for (g := 0; g <= 2; g := g + 1)
  {
    y := y0 - ph * g / 2;
    svg := concat (svg, sprintf ('<line class="grid" x1="%.1f" x2="632" y1="%.1f" y2="%.1f"/><text class="tick" x="%.1f" y="%.1f" text-anchor="end">%d</text>',
      x0, y, y, x0 - 6, y + 4, ymax * g / 2));
  }

  if (kind = 'line')
  {
    pts := '';
    for (i := 0; i < n; i := i + 1)
    {
      cx := x0 + slot * i + slot / 2;
      cy := y0 - ph * vals[i] / ymax;
      pts := concat (pts, sprintf ('%.1f,%.1f ', cx, cy));
    }
    svg := concat (svg, sprintf ('<polyline class="line" points="%s"/>', trim (pts)));
  }

  for (i := 0; i < n; i := i + 1)
  {
    v := vals[i];
    ws := week_starts[i];
    svg := concat (svg, sprintf ('<g class="m"><title>Week of %s %d, %d: %d %s</title><rect class="hit" x="%.1f" y="%.1f" width="%.1f" height="%.1f"/>',
      months[month (ws) - 1], dayofmonth (ws), year (ws), v, unit, x0 + slot * i, y0 - ph, slot, ph));
    if (kind = 'bar')
    {
      bw := slot - 2;
      if (bw > 28) bw := 28;
      if (bw < 1) bw := 1;
      h := ph * v / ymax;
      if (v > 0)
        svg := concat (svg, sprintf ('<path class="bar" d="%s"/>',
          DB.DBA.WEBLOG_SVG_BAR_PATH (x0 + slot * i + (slot - bw) / 2, y0 - h, bw, h)));
    }
    else
    {
      svg := concat (svg, sprintf ('<circle class="hover-dot" cx="%.1f" cy="%.1f" r="4"/>',
        x0 + slot * i + slot / 2, y0 - ph * v / ymax));
    }
    svg := concat (svg, '</g>');
    -- Every 4th week gets an x label, counted back from the latest week.
    if (mod (n - 1 - i, 4) = 0)
      svg := concat (svg, sprintf ('<text class="xl" x="%.1f" y="188" text-anchor="middle">%s %d</text>',
        x0 + slot * i + slot / 2, months[month (ws) - 1], dayofmonth (ws)));
  }

  -- Selective direct label: only the latest value, on the line chart.
  if (kind = 'line' and n > 0)
  {
    cx := x0 + slot * (n - 1) + slot / 2;
    cy := y0 - ph * vals[n - 1] / ymax;
    svg := concat (svg, sprintf ('<circle class="dot" cx="%.1f" cy="%.1f" r="4"/><text class="val" x="%.1f" y="%.1f" text-anchor="end">%d</text>',
      cx, cy, cx - 7, cy - 8, vals[n - 1]));
  }
  return concat (svg, '</svg>');
}
;

-- Top-N rows of a {label -> count} dictionary, as <tr> HTML, highest first.
CREATE PROCEDURE DB.DBA.WEBLOG_DASHBOARD_TOP_ROWS (IN counts ANY, IN top_n INTEGER, IN is_country INTEGER := 0)
{
  declare kv, used any;
  declare i, j, best_i, best_v, total int;
  declare rows_html VARCHAR;
  kv := dict_to_vector (counts, 0);
  used := make_array (length (kv) / 2, 'any');
  for (i := 0; i < length (kv) / 2; i := i + 1)
    aset (used, i, 0);
  rows_html := '';
  total := 0;
  for (j := 0; j < top_n; j := j + 1)
  {
    best_i := -1;
    best_v := -1;
    for (i := 0; i < length (kv) / 2; i := i + 1)
      if (used[i] = 0 and kv[2 * i + 1] > best_v)
      {
        best_i := i;
        best_v := kv[2 * i + 1];
      }
    if (best_i < 0)
      goto done;
    aset (used, best_i, 1);
    rows_html := concat (rows_html, sprintf ('<tr><td>%s</td><td class="num">%d</td></tr>',
      coalesce (case when is_country = 1 then DB.DBA.WEBLOG_COUNTRY_NAME_HTML (kv[2 * best_i]) else null end,
        DB.DBA.WEBLOG_HTML_ESC_BYTES (kv[2 * best_i])), best_v));
  }
done:
  if (rows_html = '')
    rows_html := '<tr><td colspan="2" class="hint">No data yet</td></tr>';
  return rows_html;
}
;

CREATE PROCEDURE DB.DBA.WEBLOG_DASHBOARD_ANALYTICS_HTML (IN dav_collection VARCHAR)
{
  declare coll, kpis, charts, tables, weekly_rows, rate_txt, confirm_txt VARCHAR;
  declare n, i, d, total_sub, total_conf, total_unsub, conf_n, signups_30, confirmed_30, posts_30, total_posts, base_confirmed int;
  declare conf_minutes integer;
  declare today, start_d any;
  declare signups, confirms, cumul, posts, week_starts, countries, categories, html_stems, post_rows, months any;

  coll := trim (dav_collection);
  if (subseq (coll, length (coll) - 1) <> '/') coll := coll || '/';
  months := vector ('Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec');

  -- 26 whole weeks, Monday-based, ending with the current week.
  n := 26;
  today := cast (now () as date);
  start_d := dateadd ('day', - mod (dayofweek (today) + 5, 7) - 7 * (n - 1), today);
  signups := make_array (n, 'any');
  confirms := make_array (n, 'any');
  cumul := make_array (n, 'any');
  posts := make_array (n, 'any');
  week_starts := make_array (n, 'any');
  for (i := 0; i < n; i := i + 1)
  {
    aset (signups, i, 0);
    aset (confirms, i, 0);
    aset (cumul, i, 0);
    aset (posts, i, 0);
    aset (week_starts, i, dateadd ('day', 7 * i, start_d));
  }

  total_sub := 0; total_conf := 0; total_unsub := 0; conf_n := 0; conf_minutes := 0;
  signups_30 := 0; confirmed_30 := 0; base_confirmed := 0;
  countries := dict_new (31);
  for (select WS_SUBSCRIBED_AT as _sub, WS_CONFIRMED_AT as _conf, WS_STATUS as _s, WS_COUNTRY as _c
         from DB.DBA.WEBLOG_SUBSCRIBER
        where WS_DAV_COLLECTION = coll) do
  {
    total_sub := total_sub + 1;
    if (_s = 'unsubscribed') total_unsub := total_unsub + 1;
    if (_sub is not null)
    {
      d := datediff ('day', start_d, _sub);
      if (d >= 0 and d / 7 < n) aset (signups, d / 7, signups[d / 7] + 1);
      if (datediff ('day', _sub, now ()) < 30) signups_30 := signups_30 + 1;
    }
    if (_conf is not null)
    {
      total_conf := total_conf + 1;
      if (_sub is not null and _conf >= _sub)
      {
        conf_minutes := conf_minutes + datediff ('minute', _sub, _conf);
        conf_n := conf_n + 1;
      }
      d := datediff ('day', start_d, _conf);
      if (d < 0)
        base_confirmed := base_confirmed + 1;
      else if (d / 7 < n)
        aset (confirms, d / 7, confirms[d / 7] + 1);
      if (datediff ('day', _conf, now ()) < 30) confirmed_30 := confirmed_30 + 1;
    }
    if (_s = 'confirmed')
    {
      declare ckey VARCHAR;
      -- Legacy free-text values merge with their ISO code where recognized.
      ckey := DB.DBA.WEBLOG_COUNTRY_NORMALIZE (_c);
      if (ckey is null) ckey := trim (coalesce (cast (_c as varchar), ''));
      if (ckey = '') ckey := 'Unknown';
      dict_put (countries, ckey, coalesce (dict_get (countries, ckey, 0), 0) + 1);
    }
  }
  d := base_confirmed;
  for (i := 0; i < n; i := i + 1)
  {
    d := d + confirms[i];
    aset (cumul, i, d);
  }

  -- Posts: same selection rule as the public index.vsp -- every .html, and
  -- a .md only when no .html shares its stem. RES_MOD_TIME is the date the
  -- weblog itself shows for a post.
  html_stems := dict_new (61);
  post_rows := vector ();
  for (select RES_NAME as _name, RES_MOD_TIME as _mod, RES_ID as _id
         from WS.WS.SYS_DAV_RES
        where (RES_FULL_PATH like coll || '%.html' or RES_FULL_PATH like coll || '%.md')
          and RES_FULL_PATH = coll || RES_NAME
          and RES_NAME not like '._%'
          and RES_NAME not in ('index.vsp', 'newsletter.vsp', 'dashboard.html')) do
  {
    declare dpos int;
    declare stem, ext VARCHAR;
    dpos := strrchr (_name, '.');
    stem := subseq (_name, 0, dpos);
    ext := lower (subseq (_name, dpos + 1));
    if (ext = 'html') dict_put (html_stems, stem, 1);
    post_rows := vector_concat (post_rows, vector (vector (DB.DBA.WEBLOG_POST_DATE (coll || _name, _id, _mod), _id, ext, stem)));
  }
  categories := dict_new (61);
  total_posts := 0;
  posts_30 := 0;
  for (i := 0; i < length (post_rows); i := i + 1)
  {
    declare r, parts any;
    declare j int;
    r := post_rows[i];
    if (r[2] = 'md' and dict_get (html_stems, r[3], null) is not null)
      goto next_post;
    total_posts := total_posts + 1;
    d := datediff ('day', start_d, r[0]);
    if (d >= 0 and d / 7 < n) aset (posts, d / 7, posts[d / 7] + 1);
    if (datediff ('day', r[0], now ()) < 30) posts_30 := posts_30 + 1;
    for (select P.PROP_VALUE as _cat from WS.WS.SYS_DAV_PROP P
          where P.PROP_PARENT_ID = r[1] and P.PROP_TYPE = 'R' and P.PROP_NAME = 'schema:category') do
    {
      if (_cat is not null and isstring (_cat))
      {
        parts := split_and_decode (cast (_cat as varchar), 0, '\0\0;');
        for (j := 0; j < length (parts); j := j + 1)
        {
          declare one VARCHAR;
          one := trim (parts[j]);
          if (one <> '')
            dict_put (categories, one, coalesce (dict_get (categories, one, 0), 0) + 1);
        }
      }
    }
  next_post: ;
  }

  if (total_sub = 0)
    rate_txt := '--';
  else
    rate_txt := sprintf ('%d%%', (total_conf * 100) / total_sub);
  if (conf_n = 0)
    confirm_txt := '--';
  else if (conf_minutes / conf_n < 120)
    confirm_txt := sprintf ('%d min', conf_minutes / conf_n);
  else
    confirm_txt := sprintf ('%d h', conf_minutes / conf_n / 60);

  kpis := sprintf (
    '<div class="stats">' ||
    '<div class="stat"><div class="n">%d</div><div class="l">Sign-ups, 30 days</div></div>' ||
    '<div class="stat confirmed"><div class="n">%d</div><div class="l">Confirmed, 30 days</div></div>' ||
    '<div class="stat"><div class="n">%s</div><div class="l">Confirmation rate</div></div>' ||
    '<div class="stat"><div class="n">%s</div><div class="l">Avg. time to confirm</div></div>' ||
    '<div class="stat"><div class="n">%d</div><div class="l">Posts, 30 days</div></div>' ||
    '</div>',
    signups_30, confirmed_30, rate_txt, confirm_txt, posts_30);

  charts := concat (
    '<div class="chart-grid">',
    '<figure class="chart-card"><figcaption><h3>Confirmed subscribers</h3><p class="hint">',
    sprintf ('Running total of confirmations. Unsubscribes aren&#39;t dated yet, so the %d who later unsubscribed are still counted here.', total_unsub),
    '</p></figcaption>',
    DB.DBA.WEBLOG_DASHBOARD_CHART ('line', cumul, week_starts, 'Confirmed subscribers, running total, last 26 weeks', 'confirmed in total'),
    '</figure>',
    '<figure class="chart-card"><figcaption><h3>New sign-ups per week</h3><p class="hint">Every sign-up, confirmed or not.</p></figcaption>',
    DB.DBA.WEBLOG_DASHBOARD_CHART ('bar', signups, week_starts, 'New sign-ups per week, last 26 weeks', 'sign-ups'),
    '</figure>',
    '<figure class="chart-card"><figcaption><h3>Posts published per week</h3><p class="hint">By each post&#39;s date on the weblog.</p></figcaption>',
    DB.DBA.WEBLOG_DASHBOARD_CHART ('bar', posts, week_starts, 'Posts published per week, last 26 weeks', 'posts'),
    '</figure>',
    '</div>');

  tables := concat (
    '<div class="import-grid">',
    '<div class="import-card"><h3>Confirmed subscribers by country</h3><table class="subscribers compact"><thead><tr><th>Country</th><th class="num">Subscribers</th></tr></thead><tbody>',
    DB.DBA.WEBLOG_DASHBOARD_TOP_ROWS (countries, 10, 1),
    '</tbody></table></div>',
    sprintf ('<div class="import-card"><h3>Posts by category</h3><p class="hint">Top 10 across all %d posts. A post can carry several categories.</p><table class="subscribers compact"><thead><tr><th>Category</th><th class="num">Posts</th></tr></thead><tbody>', total_posts),
    DB.DBA.WEBLOG_DASHBOARD_TOP_ROWS (categories, 10),
    '</tbody></table></div>',
    '</div>');

  weekly_rows := '';
  for (i := n - 1; i >= 0; i := i - 1)
    weekly_rows := concat (weekly_rows, sprintf ('<tr><td>%s %d, %d</td><td class="num">%d</td><td class="num">%d</td><td class="num">%d</td></tr>',
      months[month (week_starts[i]) - 1], dayofmonth (week_starts[i]), year (week_starts[i]), signups[i], cumul[i], posts[i]));

  return concat (
    '<section class="panel"><details class="collapsible" open><summary class="panel-h2">Trends &amp; Analytics</summary>',
    '<p class="panel-desc">The last 26 weeks, from subscriber sign-up/confirmation times and post dates. Post views, email opens and clicks aren&#39;t recorded yet.</p>',
    kpis, charts, tables,
    '<details class="collapsible"><summary class="panel-h3">Weekly data</summary><table class="subscribers compact"><thead><tr><th>Week of</th><th class="num">Sign-ups</th><th class="num">Confirmed (total)</th><th class="num">Posts</th></tr></thead><tbody>',
    weekly_rows,
    '</tbody></table></details>',
    '</details></section>');
}
;

CREATE PROCEDURE DB.DBA.WEBLOG_DASHBOARD_REFRESH (IN dav_collection VARCHAR)
{
  declare coll, admin_user, admin_coll, dash_rows, html VARCHAR;
  declare operator_gid INTEGER;
  declare dash_total, dash_pending, dash_confirmed, dash_unsubscribed INTEGER;
  declare stream any;
  declare rc any;
  declare admin_token, public_route, action_route, current_mode, current_content_mode, current_skin, controls_html, import_html VARCHAR;
  declare current_interval INTEGER;
  declare current_from_name, current_from_addr, current_smtp_override, current_base_url, current_admin_email, resolved_smtp, email_config_html VARCHAR;
  declare current_admin_name, current_logo_url VARCHAR;
  declare digest_scheduled, dash_scheduled INTEGER;
  declare dash_interval INTEGER;
  declare tag_schedule_html VARCHAR;
  declare email_templates_html VARCHAR;
  declare analytics_html VARCHAR;

  coll := trim (dav_collection);
  if (subseq (coll, length (coll) - 1) <> '/') coll := coll || '/';
  admin_user := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:adminDavUser', 'dba');
  -- The dashboard lists subscriber names/emails, so it is only ever written
  -- to the separate, non-public admin collection -- never back into the
  -- public blog collection, even if the location is missing.
  admin_coll := trim (DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:adminCollection', ''));
  if (admin_coll = '')
    signal ('42000', sprintf ('weblog:adminCollection is not set on %s -- redeploy with DB.DBA.WEBLOG_DAV_DEPLOY_SKINNED to create the admin collection.', coll));
  if (subseq (admin_coll, length (admin_coll) - 1) <> '/') admin_coll := admin_coll || '/';
  operator_gid := (select U_ID from DB.DBA.SYS_USERS where U_NAME = 'WEBLOG_OPERATOR' and U_IS_ROLE = 1);
  if (operator_gid is null)
    signal ('42000', 'Role WEBLOG_OPERATOR does not exist -- redeploy with DB.DBA.WEBLOG_DAV_DEPLOY_SKINNED.');
  -- admin_token is now vestigial: it is still read (and still emitted as a
  -- harmless, unused hidden form field below) purely so every existing
  -- sprintf argument list keeps its exact placeholder count -- the actual
  -- security boundary is action_route's real HTTP Digest auth_fn gate, not
  -- this value, which nothing generates or checks anymore. See
  -- DB.DBA.WEBLOG_ADMIN_AUTH_FN in deploy-weblog-skinned.sql for why.
  admin_token := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:adminActionToken', '');
  public_route := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:publicRoute', coll);
  action_route := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:actionRoute', '');
  current_mode := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterMode', 'digest');
  current_content_mode := lower (trim (DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterContentMode', 'auto')));
  if (current_content_mode <> 'snippet' and current_content_mode <> 'full') current_content_mode := 'auto';
  current_skin := lower (trim (DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:skin', 'classic')));
  if (current_skin <> 'editorial') current_skin := 'classic';
  current_interval := 10080;
  digest_scheduled := 0;
  {
    declare exit handler for sqlstate '*' { ; };
    for (select SE_INTERVAL as _i from DB.DBA.SYS_SCHEDULED_EVENT where SE_NAME = sprintf ('weblog-newsletter-digest:%s', coll)) do
    {
      current_interval := _i;
      digest_scheduled := 1;
    }
  }
  dash_interval := 5;
  dash_scheduled := 0;
  {
    declare exit handler for sqlstate '*' { ; };
    for (select SE_INTERVAL as _i from DB.DBA.SYS_SCHEDULED_EVENT where SE_NAME = sprintf ('weblog-dashboard-refresh:%s', coll)) do
    {
      dash_interval := _i;
      dash_scheduled := 1;
    }
  }

  current_from_name := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterFromName', 'Weblog Newsletter');
  current_from_addr := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterFromAddress', 'noreply@localhost');
  current_smtp_override := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterSmtpServer', '');
  current_base_url := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:newsletterConfirmBaseUrl', '');
  current_admin_email := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:adminEmail', '');
  current_admin_name := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:adminName', '');
  current_logo_url := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, 'weblog:emailLogoUrl', '');
  resolved_smtp := '(none configured)';
  {
    declare exit handler for sqlstate '*' { ; };
    if ((select count (*) from DB.DBA.SYS_PROCEDURES where P_NAME = 'DB.DBA.WEBLOG_NEWSLETTER_RESOLVE_SMTP') > 0)
    {
      declare _rs VARCHAR;
      _rs := DB.DBA.WEBLOG_NEWSLETTER_RESOLVE_SMTP (coll);
      if (_rs is not null and trim (_rs) <> '') resolved_smtp := _rs;
    }
  }

  dash_total := 0;
  dash_pending := 0;
  dash_confirmed := 0;
  dash_unsubscribed := 0;
  dash_rows := '';
  for (select WS_STATUS as _s from DB.DBA.WEBLOG_SUBSCRIBER where WS_DAV_COLLECTION = coll) do
  {
    dash_total := dash_total + 1;
    if (_s = 'pending') dash_pending := dash_pending + 1;
    else if (_s = 'confirmed') dash_confirmed := dash_confirmed + 1;
    else if (_s = 'unsubscribed') dash_unsubscribed := dash_unsubscribed + 1;
  }
  for (select WS_EMAIL as _e, WS_NAME as _n, WS_STATUS as _s, WS_TOKEN as _tok, WS_SUBSCRIBED_AT as _sub, WS_CONFIRMED_AT as _conf, WS_LAST_SENT_AT as _sent
         from DB.DBA.WEBLOG_SUBSCRIBER
        where WS_DAV_COLLECTION = coll
        order by WS_SUBSCRIBED_AT desc) do
  {
    declare action_cell VARCHAR;
    -- Reuses WEBLOG_NEWSLETTER_UNSUBSCRIBE directly (same code path a
    -- subscriber's own unsubscribe link runs, RDF-mirror retraction
    -- included) -- an admin-triggered manual unsubscribe, not a separate
    -- mechanism to keep in sync with that one.
    if (_s = 'unsubscribed' or action_route = '')
      action_cell := '--';
    else
      action_cell := sprintf (
        '<form method="post" action="%s" class="row-action"><input type="hidden" name="admin_action" value="admin_unsubscribe"/><input type="hidden" name="admin_token" value="%s"/><input type="hidden" name="sub_token" value="%s"/><button type="submit" class="secondary">Unsubscribe</button></form>',
        action_route, admin_token, _tok);
    dash_rows := concat (dash_rows, sprintf (
      '<tr><td>%V</td><td>%V</td><td><span class="badge %s">%V</span></td><td>%V</td><td>%V</td><td>%V</td><td>%s</td></tr>',
      coalesce (_n, '--'), _e, _s, _s, cast (_sub as varchar), coalesce (cast (_conf as varchar), '--'), coalesce (cast (_sent as varchar), '--'), action_cell));
  }

  -- Trends & Analytics panel. Isolated so a failure in it (e.g. an odd
  -- property value) degrades to a note instead of breaking the whole
  -- dashboard refresh.
  analytics_html := '<section class="panel"><p class="admin-note">Trends &amp; Analytics could not be generated on this refresh.</p></section>';
  {
    declare exit handler for sqlstate '*' { ; };
    analytics_html := DB.DBA.WEBLOG_DASHBOARD_ANALYTICS_HTML (coll);
  }

  -- Action forms post to the PUBLIC route's ?admin_action= dispatcher (the
  -- one thing on this static, Digest-gated page that is NOT static): the
  -- token embedded here is only ever visible to someone who already passed
  -- native Digest auth to load this very page.
  if (action_route = '')
  {
    controls_html := '<section class="panel"><p class="admin-note">Admin actions are unavailable: weblog:actionRoute is not set on this collection yet (it should be generated automatically on the next deploy -- redeploy via WEBLOG_DAV_DEPLOY_SKINNED to enable).</p></section>';
  }
  else
  {
    controls_html := sprintf (
      '<section class="panel"><details class="collapsible"><summary class="panel-h2">Delivery Settings</summary><p class="panel-desc">Configure when and how new-post notifications go out.</p>' ||
      '<div class="setting-row"><div class="setting-label">Send new-post notifications now</div><div class="setting-control"><form method="post" action="%s"><input type="hidden" name="admin_action" value="send_digest_now"/><input type="hidden" name="admin_token" value="%s"/><button type="submit" class="secondary">Send now</button></form></div></div>' ||
      '<div class="setting-row"><div class="setting-label">Delivery mode <span class="badge">%V</span></div><div class="setting-control"><form method="post" action="%s"><input type="hidden" name="admin_action" value="set_digest_mode"/><input type="hidden" name="admin_token" value="%s"/><select name="mode"><option value="digest"%s>Digest (bundle new posts)</option><option value="immediate"%s>Immediate (one email per post)</option></select><button type="submit">Save</button></form></div></div>' ||
      '<div class="setting-row"><div class="setting-label">Email content <span class="badge">%V</span></div><div class="setting-control"><form method="post" action="%s"><input type="hidden" name="admin_action" value="set_content_mode"/><input type="hidden" name="admin_token" value="%s"/><select name="content_mode"><option value="auto"%s>Auto</option><option value="snippet"%s>Always snippet</option><option value="full"%s>Always full post</option></select><button type="submit">Save</button></form></div></div>' ||
      '<div class="setting-row"><div class="setting-label">Skin <span class="badge">%V</span></div><div class="setting-control"><form method="post" action="%s"><input type="hidden" name="admin_action" value="set_skin"/><input type="hidden" name="admin_token" value="%s"/><select name="skin_choice"><option value="classic"%s>Classic</option><option value="editorial"%s>Editorial</option></select><button type="submit">Save</button></form><span class="hint">Preview: ?skin=classic or ?skin=editorial</span></div></div>' ||
      '</details></section>',
      action_route, admin_token,
      current_mode, action_route, admin_token, case when current_mode = 'digest' then ' selected="selected"' else '' end, case when current_mode = 'immediate' then ' selected="selected"' else '' end,
      current_content_mode, action_route, admin_token, case when current_content_mode = 'auto' then ' selected="selected"' else '' end, case when current_content_mode = 'snippet' then ' selected="selected"' else '' end, case when current_content_mode = 'full' then ' selected="selected"' else '' end,
      current_skin, action_route, admin_token, case when current_skin = 'classic' then ' selected="selected"' else '' end, case when current_skin = 'editorial' then ' selected="selected"' else '' end);
  }

  -- Every outbound email''s subject (and, for the ones with genuinely
  -- free-text bodies rather than generated content like the digest''s post
  -- cards) body, editable from one uniform loop instead of six near-
  -- identical hand-written blocks. Each entry: [type key, display label,
  -- subject property, subject default, body property ('''' = no editable
  -- body for this type), body default, placeholder-token hint]. Defaults
  -- here MUST match the defaults each WEBLOG_NEWSLETTER_* send procedure
  -- passes to WEBLOG_RENDER_EMAIL_TEMPLATE, so an unset property shows the
  -- admin exactly what is actually being sent.
  email_templates_html := '';
  if (action_route <> '')
  {
    declare et_types any;
    declare et_i INTEGER;
    et_types := vector (
      vector ('confirm', 'Confirmation Email', 'weblog:emailSubjectConfirm', '{{WEBLOG_TITLE}}: confirm your subscription',
        'weblog:emailBodyConfirm', 'Please confirm your subscription by opening this link:\r\n\r\n{{CONFIRM_URL}}\r\n\r\nIf you did not request this, ignore this message -- you will not be subscribed unless you click the link above.\r\n',
        'Tokens: {{WEBLOG_TITLE}}, {{CONFIRM_URL}} (required).'),
      vector ('digest', 'Digest Email', 'weblog:emailSubjectDigest', '{{WEBLOG_TITLE}}: new posts this week',
        'weblog:emailIntroDigest', '',
        'Subject tokens: {{WEBLOG_TITLE}}, {{POST_COUNT}}. Body is an optional intro paragraph shown above the post cards -- leave blank for none.'),
      vector ('immediate', 'Immediate-Mode Email', 'weblog:emailSubjectImmediate', '{{WEBLOG_TITLE}}: {{POST_TITLE}}',
        '', '',
        'Tokens: {{WEBLOG_TITLE}}, {{POST_TITLE}}. Subject only -- the body is the post itself (immediate mode sends one email per post).'),
      vector ('activation', 'Welcome Email (imported subscribers)', 'weblog:emailSubjectActivation', '{{WEBLOG_TITLE}}: you have been added to our mailing list',
        'weblog:emailBodyActivation', '{{GREETING}}You have been added to the {{WEBLOG_TITLE}} mailing list by the site administrator.\r\n\r\nIf you would rather not receive it, you can unsubscribe at any time:\r\n\r\n{{UNSUBSCRIBE_URL}}\r\n\r\nNo action is needed if you would like to stay on the list.\r\n',
        'Sent to every subscriber added by CSV, RDF or manual import (each import form can also give its own message for that batch). Placeholders: {{NAME}} and {{FIRST_NAME}} ("Subscriber" when none was imported), {{EMAIL}}, {{ADMIN_NAME}} (Email Server Config > Admin name, else the sender name), {{WEBLOG_TITLE}}, {{WEBLOG_URL}}, {{GREETING}} (blank, or "Hi Name,"), {{UNSUBSCRIBE_URL}} (optional -- every email carries an unsubscribe link anyway).'),
      vector ('unsubscribe_notice', 'Admin-Unsubscribe Notice', 'weblog:emailSubjectUnsubscribeNotice', '{{WEBLOG_TITLE}}: you have been unsubscribed',
        'weblog:emailBodyUnsubscribeNotice', '{{GREETING}}You have been removed from the {{WEBLOG_TITLE}} mailing list by the site administrator. You will not receive any further digest emails at this address.\r\n\r\nIf this was a mistake, you can subscribe again at any time:\r\n\r\n{{RESUBSCRIBE_URL}}\r\n',
        'Tokens: {{WEBLOG_TITLE}}, {{GREETING}}, {{RESUBSCRIBE_URL}} (required).'),
      vector ('admin_alert', 'Admin Operational Alerts', 'weblog:emailSubjectAdminAlert', '{{WEBLOG_TITLE}} admin: {{SUBJECT_SUFFIX}}',
        '', '',
        'Tokens: {{WEBLOG_TITLE}}, {{SUBJECT_SUFFIX}}. Subject only -- sent to weblog:adminEmail for a new confirmed subscriber or a failed digest batch; body content is generated per alert.')
    );
    email_templates_html := '<section class="panel"><details class="collapsible"><summary class="panel-h2">Email Templates</summary><p class="panel-desc">Customize the subject (and, where shown, body) of every outbound email. Unmodified fields show exactly what is sent today.</p>';
    for (et_i := 0; et_i < length (et_types); et_i := et_i + 1)
    {
      declare et_key, et_label, et_subj_prop, et_subj_default, et_body_prop, et_body_default, et_hint VARCHAR;
      declare et_cur_subj, et_cur_body VARCHAR;
      et_key := et_types[et_i][0]; et_label := et_types[et_i][1];
      et_subj_prop := et_types[et_i][2]; et_subj_default := et_types[et_i][3];
      et_body_prop := et_types[et_i][4]; et_body_default := et_types[et_i][5];
      et_hint := et_types[et_i][6];
      et_cur_subj := DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, et_subj_prop, et_subj_default);
      et_cur_body := case when et_body_prop = '' then null else DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (coll, et_body_prop, et_body_default) end;
      email_templates_html := concat (email_templates_html, sprintf (
        '<details class="collapsible"><summary class="panel-h3">%V</summary><form method="post" action="%s"><input type="hidden" name="admin_action" value="set_email_template"/><input type="hidden" name="admin_token" value="%s"/><input type="hidden" name="template_type" value="%s"/><div class="nl-field"><label>Subject</label><input type="text" name="subject" value="%V"/></div>',
        et_label, action_route, admin_token, et_key, et_cur_subj));
      if (et_cur_body is not null)
        email_templates_html := concat (email_templates_html, sprintf ('<div class="nl-field"><label>Body</label><textarea name="body" rows="5" style="width:100%%;">%V</textarea></div>', et_cur_body));
      email_templates_html := concat (email_templates_html, sprintf (
        '<p class="hint">%V</p><button type="submit">Save</button></form>' ||
        '<form method="post" action="%s"><input type="hidden" name="admin_action" value="set_email_template"/><input type="hidden" name="admin_token" value="%s"/><input type="hidden" name="template_type" value="%s"/><input type="hidden" name="reset" value="1"/><button type="submit" class="secondary">Reset to Default</button></form></details>',
        et_hint, action_route, admin_token, et_key));
    }
    email_templates_html := concat (email_templates_html, '</details></section>');
  }

  -- Sender identity, SMTP relay override, and the base URL used to build
  -- every absolute link in an email -- previously only settable via a raw
  -- DAV_PROP_SET call. resolved_smtp shows what WEBLOG_NEWSLETTER_RESOLVE_SMTP
  -- actually picks when the override is blank, so the admin isn't guessing.
  email_config_html := '';
  if (action_route <> '')
  {
    email_config_html := sprintf (
      '<section class="panel"><details class="collapsible"><summary class="panel-h2">Email Server Config</summary><p class="panel-desc">Sender identity, SMTP relay override, and the base URL used to build absolute links in every email.</p>' ||
      '<form method="post" action="%s" class="manual-add-form"><input type="hidden" name="admin_action" value="set_email_config"/><input type="hidden" name="admin_token" value="%s"/>' ||
      '<table class="manual-add"><tbody>' ||
      '<tr><td>From name</td><td><input type="text" name="from_name" value="%V"/></td></tr>' ||
      '<tr><td>From address</td><td><input type="email" name="from_address" value="%V"/></td></tr>' ||
      '<tr><td>Admin email</td><td><input type="email" name="admin_email" value="%V" placeholder="you@example.org"/></td></tr>' ||
      '<tr><td>Admin name</td><td><input type="text" name="admin_name" value="%V" placeholder="Signs emails as {{ADMIN_NAME}}"/></td></tr>' ||
      '<tr><td>Logo image URL</td><td><input type="text" name="logo_url" value="%V" placeholder="blank = OpenLink logo; none = no logo; or a PNG/JPEG URL"/></td></tr>' ||
      '<tr><td>SMTP server override</td><td><input type="text" name="smtp_server" value="%V" placeholder="blank = use server default"/></td></tr>' ||
      '<tr><td>Base URL</td><td><input type="text" name="confirm_base_url" value="%V" placeholder="https://example.org"/></td></tr>' ||
      '</tbody></table>' ||
      '<button type="submit">Save</button>' ||
      '<p class="hint">Currently resolved SMTP relay: <strong>%V</strong>. Base URL is required for any email link (post, unsubscribe) to work. Admin email is used as Reply-To on outgoing newsletter mail and receives operational alerts (new confirmed subscribers, failed digest sends) -- leave it blank to disable both.</p>' ||
      '</form></details></section>',
      action_route, admin_token, current_from_name, current_from_addr, current_admin_email, current_admin_name, current_logo_url, current_smtp_override, current_base_url, resolved_smtp);
  }

  -- Admin-only bulk onboarding: imported rows land 'confirmed' immediately
  -- (the admin is vouching for the list) and each gets an activation-notice
  -- email with an unsubscribe link -- see WEBLOG_NEWSLETTER_IMPORT_ONE.
  -- Two separate forms (CSV vs RDF) since they need different fields
  -- (a format selector for RDF) and mixing file inputs of different
  -- purposes into one multipart form invites uploading the wrong kind.
  import_html := '';
  if (action_route <> '')
  {
    declare manual_rows_html VARCHAR;
    declare mi INTEGER;
    manual_rows_html := '';
    for (mi := 1; mi <= 5; mi := mi + 1)
    {
      manual_rows_html := concat (manual_rows_html, sprintf (
        '<tr><td><input type="text" name="name%d" placeholder="Name (optional)"/></td><td><input type="email" name="email%d" placeholder="email@example.org"/></td></tr>',
        mi, mi));
    }

    import_html := sprintf (
      '<section class="panel"><details class="collapsible"><summary class="panel-h2">Import Subscribers</summary><p class="panel-desc">Admin-only onboarding: added subscribers are marked confirmed immediately and sent an activation notice with an unsubscribe link -- no confirm-click required, but they can opt out.</p>' ||
      '<div class="import-grid">' ||
      '<div class="import-card"><h3>CSV Upload</h3><p class="hint">Header row with "email" (required) and optional "name" / "country" columns. Country may be an ISO code ("US") or a name; anything unrecognized is left blank.</p><form method="post" action="%s" enctype="multipart/form-data"><input type="hidden" name="admin_action" value="import_subscribers_csv"/><input type="hidden" name="admin_token" value="%s"/><input type="file" name="importfile" accept=".csv,text/csv" required/><details class="collapsible"><summary class="panel-h3">Welcome email for this import (optional)</summary><div class="nl-field"><label>Subject</label><input type="text" name="welcome_subject" placeholder="Blank = the saved Welcome Email template"/></div><div class="nl-field"><label>Message</label><textarea name="welcome_body" rows="8" style="width:100%%;" placeholder="Dear {{NAME}},&#10;&#10;...&#10;&#10;Regards,&#10;{{ADMIN_NAME}}"></textarea></div><p class="hint">Used for this import only; leave blank for the saved Welcome Email. Placeholders: {{NAME}}, {{FIRST_NAME}}, {{EMAIL}}, {{ADMIN_NAME}}, {{WEBLOG_TITLE}}, {{WEBLOG_URL}}. An unsubscribe link is always included.</p></details><button type="submit">Import CSV</button></form></div>' ||
      '<div class="import-card"><h3>RDF Upload</h3><p class="hint">Looks for schema:Person / schema:email (+ optional schema:name / schema:addressCountry; name and country not extracted for JSON-LD).</p><form method="post" action="%s" enctype="multipart/form-data"><select name="rdf_format"><option value="turtle">Turtle</option><option value="jsonld">JSON-LD</option><option value="ntriples">N-Triples</option><option value="nquads">N-Quads</option><option value="trig">TriG</option></select><input type="hidden" name="admin_action" value="import_subscribers_rdf"/><input type="hidden" name="admin_token" value="%s"/><input type="file" name="importfile" accept=".ttl,.jsonld,.json,.nt,.nq,.trig,.n3" required/><details class="collapsible"><summary class="panel-h3">Welcome email for this import (optional)</summary><div class="nl-field"><label>Subject</label><input type="text" name="welcome_subject" placeholder="Blank = the saved Welcome Email template"/></div><div class="nl-field"><label>Message</label><textarea name="welcome_body" rows="8" style="width:100%%;" placeholder="Dear {{NAME}},&#10;&#10;...&#10;&#10;Regards,&#10;{{ADMIN_NAME}}"></textarea></div><p class="hint">Used for this import only; leave blank for the saved Welcome Email. Placeholders: {{NAME}}, {{FIRST_NAME}}, {{EMAIL}}, {{ADMIN_NAME}}, {{WEBLOG_TITLE}}, {{WEBLOG_URL}}. An unsubscribe link is always included.</p></details><button type="submit">Import RDF</button></form></div>' ||
      '<div class="import-card"><h3>Manual Entry</h3><p class="hint">Fill in one or more rows -- blank email rows are ignored.</p><form method="post" action="%s"><input type="hidden" name="admin_action" value="import_subscribers_manual"/><input type="hidden" name="admin_token" value="%s"/><table class="manual-add"><thead><tr><th>Name</th><th>Email</th></tr></thead><tbody>%s</tbody></table><details class="collapsible"><summary class="panel-h3">Welcome email for this import (optional)</summary><div class="nl-field"><label>Subject</label><input type="text" name="welcome_subject" placeholder="Blank = the saved Welcome Email template"/></div><div class="nl-field"><label>Message</label><textarea name="welcome_body" rows="8" style="width:100%%;" placeholder="Dear {{NAME}},&#10;&#10;...&#10;&#10;Regards,&#10;{{ADMIN_NAME}}"></textarea></div><p class="hint">Used for this import only; leave blank for the saved Welcome Email. Placeholders: {{NAME}}, {{FIRST_NAME}}, {{EMAIL}}, {{ADMIN_NAME}}, {{WEBLOG_TITLE}}, {{WEBLOG_URL}}. An unsubscribe link is always included.</p></details><button type="submit">Add Subscribers</button></form></div>' ||
      '</div></details></section>',
      action_route, admin_token,
      action_route, admin_token,
      action_route, admin_token, manual_rows_html);
  }

  -- Per-post schema:category (tag) / schema:position (pin) metadata --
  -- index.vsp already reads and filters on both (category facet, pinned
  -- post) but until now the only way to WRITE either was a raw
  -- DAV_PROP_SET call. Pinning is delegated to WEBLOG_DAV_SET_PIN (from
  -- the separate, optional register-weblog-pinning-tool.sql template,
  -- which already implements the "only one post pinned at a time"
  -- invariant correctly) when installed; category is set directly here
  -- since it has no such invariant to preserve.
  -- Also surfaces the two background jobs this collection can run
  -- (SYS_SCHEDULED_EVENT-backed) with an on/off toggle plus interval,
  -- instead of only the newsletter digest's interval being editable and
  -- the dashboard's own auto-refresh having no admin control at all.
  tag_schedule_html := '';
  if (action_route <> '')
  {
    declare posts_rows, categories_datalist VARCHAR;
    declare digest_status_class, digest_status_text, dash_status_class, dash_status_text VARCHAR;
    declare cat_dict any;
    declare post_count INTEGER;
    posts_rows := '';
    categories_datalist := '';
    cat_dict := dict_new (31);
    post_count := 0;
    for (select RES_ID as _rid, RES_NAME as _rname, RES_MOD_TIME as _rmod
           from WS.WS.SYS_DAV_RES
          where (RES_FULL_PATH like coll || '%.html' or RES_FULL_PATH like coll || '%.md')
            and RES_FULL_PATH = coll || RES_NAME
            and RES_NAME not like '._%'
            and RES_NAME <> 'index.vsp'
            and RES_NAME <> 'dashboard.html'
          order by RES_NAME asc) do
    {
      declare _cat, _pos, _pin_target, _pin_label, _pin_badge, _title VARCHAR;
      _cat := null;
      _pos := null;
      for (select PROP_VALUE as _v, PROP_NAME as _n from WS.WS.SYS_DAV_PROP
            where PROP_PARENT_ID = _rid and PROP_TYPE = 'R' and PROP_NAME in ('schema:category', 'schema:position')) do
      {
        if (_n = 'schema:category') _cat := cast (_v as varchar);
        else if (_n = 'schema:position') _pos := cast (_v as varchar);
      }
      -- category-options datalist: existing values become one-click
      -- suggestions (the "auto" side of tagging) while the same input
      -- stays a free-text field for anything new (the "manual" side) --
      -- one field, two ways to fill it in, rather than a separate
      -- dropdown-only vs type-only choice.
      if (_cat is not null and trim (_cat) <> '' and dict_get (cat_dict, trim (_cat), null) is null)
      {
        dict_put (cat_dict, trim (_cat), 1);
        categories_datalist := concat (categories_datalist, sprintf ('<option value="%V"></option>', trim (_cat)));
      }
      if (_pos = '1')
      {
        _pin_target := '0';
        _pin_label := 'Unpin';
        _pin_badge := '<span class="badge confirmed">Pinned</span>';
      }
      else
      {
        _pin_target := '1';
        _pin_label := 'Pin';
        _pin_badge := '';
      }
      -- Per-row forms, not a single shared post-picker + Save at the
      -- bottom: category and pin are independent one-click/one-field
      -- actions right next to the post they act on, and submitting one
      -- never touches the other's value.
      -- Title, filename and date on every row, plus data-* attributes the
      -- search / sort / paging script below works from: with ~300 posts a
      -- single filename-ordered list made a given post hard to find.
      post_count := post_count + 1;
      -- Escaped by WEBLOG_HTML_ESC_BYTES and emitted with %s, like the
      -- labels above: %V re-encoded the UTF-8 bytes of a title, so an em
      -- dash came out as mojibake.
      _title := DB.DBA.WEBLOG_HTML_ESC_BYTES (DB.DBA.WEBLOG_NEWSLETTER_POST_TITLE (coll, _rname));
      posts_rows := concat (posts_rows, sprintf (
        '<tr class="post-row" data-name="%V" data-title="%s" data-mod="%s" data-pinned="%d"><td><a class="post-link" href="%s?post=%U" target="_blank" rel="noopener">%s</a> %s<div class="post-file">%V &middot; %s</div></td>' ||
        '<td><form method="post" action="%s" class="row-action row-tag"><input type="hidden" name="admin_action" value="set_post_category"/><input type="hidden" name="admin_token" value="%s"/><input type="hidden" name="post_name" value="%V"/><input type="text" name="category" list="category-options" value="%V" placeholder="Uncategorized"/><button type="submit" class="secondary">Save</button></form></td>' ||
        '<td><form method="post" action="%s" class="row-action"><input type="hidden" name="admin_action" value="set_post_pin"/><input type="hidden" name="admin_token" value="%s"/><input type="hidden" name="post_name" value="%V"/><input type="hidden" name="pinned" value="%s"/><button type="submit" class="secondary">%s</button></form></td></tr>',
        _rname, _title,
        sprintf ('%04d-%02d-%02d %02d:%02d', year (_rmod), month (_rmod), dayofmonth (_rmod), hour (_rmod), minute (_rmod)),
        case when _pos = '1' then 1 else 0 end,
        public_route, _rname, _title, _pin_badge,
        _rname, sprintf ('%04d-%02d-%02d', year (_rmod), month (_rmod), dayofmonth (_rmod)),
        action_route, admin_token, _rname, coalesce (_cat, ''),
        action_route, admin_token, _rname, _pin_target, _pin_label));
    }

    digest_status_class := case when digest_scheduled = 1 then 'confirmed' else 'unsubscribed' end;
    digest_status_text := case when digest_scheduled = 1 then 'Scheduled' else 'Off' end;
    dash_status_class := case when dash_scheduled = 1 then 'confirmed' else 'unsubscribed' end;
    dash_status_text := case when dash_scheduled = 1 then 'Scheduled' else 'Off' end;

    tag_schedule_html := sprintf (
      '<section class="panel"><details class="collapsible"><summary class="panel-h2">Tagging &amp; Scheduling</summary><p class="panel-desc">Per-post category/pin metadata, and this collection''s background jobs.</p>' ||
      '<datalist id="category-options">%s</datalist>' ||
      '<details class="collapsible"><summary class="panel-h3">Post Tags &amp; Pinning</summary>' ||
      '<div class="post-tools"><input type="search" id="post-filter" placeholder="Search posts by title or filename" aria-label="Search posts"/>' ||
      '<select id="post-sort" aria-label="Sort posts"><option value="new">Newest first</option><option value="old">Oldest first</option><option value="az">Title A&ndash;Z</option><option value="za">Title Z&ndash;A</option></select>' ||
      '<span id="post-count" class="post-count"></span></div>' ||
      '<table class="subscribers" id="post-table" data-post-count="%d"><thead><tr><th>Post</th><th>Category</th><th>Pinned</th></tr></thead><tbody>%s</tbody></table>' ||
      '<nav class="pager" id="post-pager" aria-label="Post pages"><button type="button" class="secondary" data-page="prev">Previous</button><span id="post-page-label"></span><button type="button" class="secondary" data-page="next">Next</button></nav></details>' ||
      '<details class="collapsible"><summary class="panel-h3">Scheduled Jobs</summary>' ||
      '<div class="setting-row"><div class="setting-label">Newsletter digest check <span class="badge %s">%V</span></div><div class="setting-control"><form method="post" action="%s"><input type="hidden" name="admin_action" value="set_digest_schedule"/><input type="hidden" name="admin_token" value="%s"/><select name="digest_enabled"><option value="1"%s>On</option><option value="0"%s>Off</option></select><input type="number" name="minutes" min="1" value="%d"/><button type="submit">Save</button></form></div></div>' ||
      '<div class="setting-row"><div class="setting-label">Dashboard auto-refresh <span class="badge %s">%V</span></div><div class="setting-control"><form method="post" action="%s"><input type="hidden" name="admin_action" value="set_dashboard_schedule"/><input type="hidden" name="admin_token" value="%s"/><select name="dash_enabled"><option value="1"%s>On</option><option value="0"%s>Off</option></select><input type="number" name="dash_minutes" min="1" value="%d"/><button type="submit">Save</button></form></div></div>' ||
      '</details>' ||
      '</details></section>',
      categories_datalist,
      post_count, posts_rows,
      digest_status_class, digest_status_text, action_route, admin_token, case when digest_scheduled = 1 then ' selected="selected"' else '' end, case when digest_scheduled = 0 then ' selected="selected"' else '' end, current_interval,
      dash_status_class, dash_status_text, action_route, admin_token, case when dash_scheduled = 1 then ' selected="selected"' else '' end, case when dash_scheduled = 0 then ' selected="selected"' else '' end, dash_interval);
  }

  html := sprintf (
    '<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"/><meta name="viewport" content="width=device-width, initial-scale=1"/><title>Subscriber Dashboard</title><style>' ||
    ':root{--accent:#1f4e79;--accent-soft:#eaf1f8;--bg:#f5f7fa;--surface:#ffffff;--border:#e1e7ee;--text:#172838;--muted:#64748b;--ok:#1a7f4e;--ok-bg:#e7f6ee;--warn:#b7791f;--warn-bg:#fdf3e2;--danger:#b3261e;--danger-bg:#fbeceb;--radius:10px;--shadow:0 1px 2px rgba(15,23,42,.04),0 1px 8px rgba(15,23,42,.05);}' ||
    -- Manual toggle overrides the OS preference: the media query is guarded
    -- with :not([data-theme="light"]) so an explicit light choice while the
    -- OS is in dark mode isn''t clobbered back to dark by the media query
    -- (this exact gap existed here before the toggle was added -- the
    -- established weblog-skin toggle in deploy-weblog-skinned.sql already
    -- guards it this way, reused verbatim rather than reinvented).
    '@media (prefers-color-scheme:dark){:root:not([data-theme="light"]){--accent:#4db8ff;--accent-soft:#12293d;--bg:#0f1620;--surface:#161f2c;--border:#263241;--text:#e7edf5;--muted:#93a2b5;--ok:#3ed08c;--ok-bg:#0f2c20;--warn:#f0b429;--warn-bg:#2e2510;--danger:#ff6b64;--danger-bg:#331416;--shadow:0 1px 2px rgba(0,0,0,.4),0 1px 10px rgba(0,0,0,.35);}}' ||
    'html[data-theme="dark"]{--accent:#4db8ff;--accent-soft:#12293d;--bg:#0f1620;--surface:#161f2c;--border:#263241;--text:#e7edf5;--muted:#93a2b5;--ok:#3ed08c;--ok-bg:#0f2c20;--warn:#f0b429;--warn-bg:#2e2510;--danger:#ff6b64;--danger-bg:#331416;--shadow:0 1px 2px rgba(0,0,0,.4),0 1px 10px rgba(0,0,0,.35);}' ||
    'html[data-theme="light"]{--accent:#1f4e79;--accent-soft:#eaf1f8;--bg:#f5f7fa;--surface:#ffffff;--border:#e1e7ee;--text:#172838;--muted:#64748b;--ok:#1a7f4e;--ok-bg:#e7f6ee;--warn:#b7791f;--warn-bg:#fdf3e2;--danger:#b3261e;--danger-bg:#fbeceb;--shadow:0 1px 2px rgba(15,23,42,.04),0 1px 8px rgba(15,23,42,.05);}' ||
    '*{box-sizing:border-box;}body{font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Helvetica,Arial,sans-serif;background:var(--bg);color:var(--text);margin:0;padding:2.5rem 1.5rem;}' ||
    'main{max-width:64rem;margin:0 auto;}' ||
    '.page-head{display:flex;align-items:flex-start;justify-content:space-between;gap:1rem;flex-wrap:wrap;margin-bottom:1.75rem;}.page-head h1{font-size:1.55rem;margin:0 0 .3rem;letter-spacing:-.01em;}.page-head p{margin:0;color:var(--muted);font-size:.92rem;}' ||
    -- A sliding switch (track + icons at each end + a moving thumb), not an
    -- icon-only button that swaps glyph on click: the earlier icon button
    -- read as an unlabeled blank square at this size (confirmed live via
    -- its own verification screenshot) -- a switch is self-explanatory by
    -- shape alone (this IS a two-state toggle) even before either icon
    -- registers, and is the conventional pattern for exactly this control
    -- in dashboard/settings UI (GitHub, Stripe, Notion, Linear, etc.).
    '.theme-switch{display:inline-flex;align-items:center;gap:.5rem;background:none;border:none;padding:0;cursor:pointer;flex:0 0 auto;}' ||
    '.theme-switch-label{font-size:.78rem;color:var(--muted);font-weight:600;}' ||
    '.theme-switch-track{position:relative;display:inline-flex;align-items:center;justify-content:space-between;width:3.4rem;height:1.7rem;border-radius:999px;background:var(--border);padding:0 .35rem;box-sizing:border-box;transition:background .2s ease;}' ||
    '.theme-switch-track svg{position:relative;z-index:1;width:.8rem;height:.8rem;fill:none;stroke:var(--muted);stroke-width:2;pointer-events:none;}' ||
    '.theme-switch-thumb{position:absolute;top:.15rem;left:.15rem;width:1.4rem;height:1.4rem;border-radius:50%%;background:var(--surface);box-shadow:0 1px 3px rgba(0,0,0,.3);transition:transform .2s ease;}' ||
    -- Thumb position and track tint track the EFFECTIVE theme, same
    -- explicit-choice-wins-over-OS-preference precedence as the rest of the
    -- page''s own colors, so the switch never shows a state that contradicts
    -- what''s actually on screen.
    '@media (prefers-color-scheme:dark){:root:not([data-theme="light"]) .theme-switch-thumb{transform:translateX(1.7rem);}:root:not([data-theme="light"]) .theme-switch-track{background:var(--accent-soft);}}' ||
    'html[data-theme="dark"] .theme-switch-thumb{transform:translateX(1.7rem);}html[data-theme="dark"] .theme-switch-track{background:var(--accent-soft);}' ||
    '.row-action{margin:0;}.row-action button{padding:.25rem .6rem;font-size:.78rem;white-space:nowrap;}' ||
    '.row-tag{display:flex;gap:.4rem;align-items:center;}.row-tag input[type="text"]{width:8rem;padding:.25rem .5rem;font-size:.78rem;}' ||
    '.post-tools{display:flex;flex-wrap:wrap;gap:.5rem;align-items:center;margin:.5rem 0 .75rem;}.post-tools input[type="search"]{flex:1 1 14rem;min-width:0;padding:.4rem .6rem;font-size:.84rem;}.post-tools select{padding:.4rem .5rem;font-size:.84rem;}' ||
    '.post-count{color:var(--muted);font-size:.8rem;}.post-link{font-weight:600;}.post-file{color:var(--muted);font-size:.72rem;margin-top:.15rem;word-break:break-all;}' ||
    '.pager{display:flex;gap:.75rem;align-items:center;justify-content:flex-end;margin-top:.75rem;font-size:.82rem;color:var(--muted);}.pager button{padding:.3rem .8rem;font-size:.8rem;}.pager button:disabled{opacity:.4;cursor:default;}' ||
    '.stats{display:grid;grid-template-columns:repeat(auto-fit,minmax(9.5rem,1fr));gap:.85rem;margin-bottom:1.75rem;}' ||
    '.stat{background:var(--surface);border:1px solid var(--border);border-left:3px solid var(--accent);border-radius:var(--radius);box-shadow:var(--shadow);padding:1rem 1.15rem;}' ||
    '.stat.pending{border-left-color:var(--warn);}.stat.confirmed{border-left-color:var(--ok);}.stat.unsubscribed{border-left-color:var(--danger);}' ||
    '.stat .n{font-size:1.7rem;font-weight:700;line-height:1.1;}.stat .l{color:var(--muted);font-size:.72rem;text-transform:uppercase;letter-spacing:.06em;margin-top:.25rem;}' ||
    'section.panel{background:var(--surface);border:1px solid var(--border);border-radius:var(--radius);box-shadow:var(--shadow);padding:1.4rem 1.5rem;margin-bottom:1.5rem;}' ||
    'section.panel h2{font-size:1rem;margin:0 0 .2rem;}section.panel h3{font-size:.88rem;margin:0 0 .3rem;}section.panel .panel-desc{color:var(--muted);font-size:.82rem;margin:0 0 1.1rem;}' ||
    -- Collapsed by default (no open attribute) -- Subscribers, Post Tags &
    -- Pinning, and Scheduled Jobs can all get long, and a freshly opened
    -- dashboard shouldn''t force scrolling past all of them to reach
    -- Delivery Settings/Email Server Config. Native <details>, no JS.
    'details.collapsible{margin:1rem 0;}details.collapsible:first-of-type{margin-top:0;}' ||
    'details.collapsible>summary{cursor:pointer;list-style:none;display:flex;align-items:center;gap:.45rem;}' ||
    'details.collapsible>summary::-webkit-details-marker{display:none;}' ||
    'details.collapsible>summary::before{content:"\\25B6";font-size:.65rem;color:var(--muted);transition:transform .15s ease;display:inline-block;}' ||
    'details.collapsible[open]>summary::before{transform:rotate(90deg);}' ||
    'summary.panel-h2{font-size:1rem;font-weight:700;margin:0 0 .2rem;}summary.panel-h3{font-size:.88rem;font-weight:600;margin:0 0 .3rem;}' ||
    'details.collapsible>summary .count-badge{color:var(--muted);font-weight:500;font-size:.82rem;}' ||
    'details.collapsible[open]>summary{margin-bottom:.9rem;}' ||
    '.setting-row{display:flex;align-items:center;justify-content:space-between;gap:1rem;padding:.7rem 0;border-bottom:1px solid var(--border);flex-wrap:wrap;}.setting-row:last-of-type{border-bottom:none;padding-bottom:0;}' ||
    '.setting-label{font-weight:600;font-size:.88rem;white-space:nowrap;}.setting-control{display:flex;align-items:center;gap:.55rem;flex-wrap:wrap;}' ||
    '.setting-control form{display:flex;align-items:center;gap:.55rem;flex-wrap:wrap;}' ||
    '.badge{display:inline-flex;align-items:center;font-size:.72rem;font-weight:600;padding:.15rem .55rem;border-radius:999px;background:var(--accent-soft);color:var(--accent);}' ||
    '.badge.pending{background:var(--warn-bg);color:var(--warn);}.badge.confirmed{background:var(--ok-bg);color:var(--ok);}.badge.unsubscribed{background:var(--danger-bg);color:var(--danger);}' ||
    'select,input[type="number"],input[type="text"],input[type="email"],input[type="file"]{font:inherit;font-size:.86rem;padding:.4rem .6rem;border:1px solid var(--border);border-radius:6px;background:var(--surface);color:var(--text);}' ||
    'input[type="number"]{width:5.5rem;}' ||
    'button{font:inherit;font-size:.86rem;font-weight:600;padding:.45rem 1rem;border-radius:6px;border:1px solid var(--accent);cursor:pointer;background:var(--accent);color:#fff;}' ||
    'button:hover{filter:brightness(1.1);}button.secondary{background:var(--surface);color:var(--accent);}' ||
    '.import-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(15rem,1fr));gap:1rem;}' ||
    '.import-card{border:1px solid var(--border);border-radius:8px;padding:1rem;}.import-card form{display:flex;flex-direction:column;gap:.5rem;align-items:stretch;}' ||
    'table.manual-add{width:100%%;margin-bottom:.2rem;}table.manual-add input{width:100%%;}' ||
    'table.subscribers{width:100%%;border-collapse:collapse;}table.subscribers th,table.subscribers td{text-align:left;padding:.55rem .7rem;border-bottom:1px solid var(--border);font-size:.84rem;}' ||
    'table.subscribers th{text-transform:uppercase;font-size:.68rem;letter-spacing:.06em;color:var(--muted);}table.subscribers tbody tr:hover{background:var(--accent-soft);}' ||
    '.chart-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(18rem,1fr));gap:1rem;margin:0 0 1.25rem;}' ||
    'figure.chart-card{margin:0;border:1px solid var(--border);border-radius:8px;padding:.9rem 1rem;min-width:0;}figure.chart-card h3{margin:0;font-size:.88rem;}figure.chart-card .hint{margin:.15rem 0 .6rem;}' ||
    'svg.chart{display:block;width:100%%;height:auto;}svg.chart .grid{stroke:var(--border);stroke-width:1;}svg.chart .tick,svg.chart .xl{fill:var(--muted);font-size:11px;}svg.chart .val{fill:var(--text);font-size:11px;font-weight:600;}' ||
    'svg.chart .bar{fill:var(--accent);}svg.chart .line{fill:none;stroke:var(--accent);stroke-width:2;stroke-linejoin:round;stroke-linecap:round;}svg.chart .dot{fill:var(--accent);stroke:var(--surface);stroke-width:2;}' ||
    'svg.chart .hit{fill:var(--accent-soft);fill-opacity:0;}svg.chart g.m:hover .hit{fill-opacity:.7;}svg.chart .hover-dot{fill:var(--accent);stroke:var(--surface);stroke-width:2;opacity:0;}svg.chart g.m:hover .hover-dot{opacity:1;}' ||
    'table.compact th,table.compact td{padding:.4rem .6rem;}table.subscribers .num{text-align:right;font-variant-numeric:tabular-nums;}' ||
    '.hint{color:var(--muted);font-size:.78rem;}.refreshed{color:var(--muted);font-size:.78rem;margin-top:1.5rem;}.admin-note{color:var(--danger);}' ||
    '.admin-banner{display:flex;justify-content:space-between;align-items:center;gap:1rem;background:var(--accent-soft);border:1px solid var(--accent);color:var(--text);border-radius:8px;padding:.75rem 1rem;margin-bottom:1.25rem;font-size:.86rem;}' ||
    '.admin-banner button{background:none;border:none;color:var(--muted);cursor:pointer;font-size:.8rem;padding:0;text-decoration:underline;}' ||
    '</style>' ||
    -- FOUC guard: applies a stored manual choice before first paint, same
    -- idiom as the public weblog''s own toggle (deploy-weblog-skinned.sql)
    -- -- a distinct localStorage key so the admin''s dashboard theme choice
    -- doesn''t silently also flip their reader-facing site theme, or vice
    -- versa. Double-quoted JS strings throughout: this file is a plain
    -- (non-nested) SQL string literal, so no quote-doubling is needed here
    -- the way the nested deploy-weblog-skinned.sql required.
    '<script>(function(){try{var s=window.localStorage.getItem("weblog-dashboard-theme");if(s==="dark"||s==="light")document.documentElement.setAttribute("data-theme",s);}catch(e){}})();</script>' ||
    '</head><body><main>' ||
    '<div class="page-head"><div><h1>Subscriber Dashboard</h1><p>Newsletter subscribers, delivery settings, and onboarding tools for this weblog.</p></div><button class="theme-switch" type="button" role="switch" aria-checked="false" aria-label="Toggle light and dark theme" title="Toggle theme" data-theme-toggle><span class="theme-switch-track"><svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="4"/><path d="M12 2v3M12 19v3M4.2 4.2l2.1 2.1M17.7 17.7l2.1 2.1M2 12h3M19 12h3M4.2 19.8l2.1-2.1M17.7 6.3l2.1-2.1"/></svg><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M21 12.8A8.8 8.8 0 1 1 11.2 3 6.8 6.8 0 0 0 21 12.8z"/></svg><span class="theme-switch-thumb"></span></span></button></div>' ||
    '<div id="admin-banner-slot"></div>' ||
    '<div class="stats"><div class="stat"><div class="n">%d</div><div class="l">Total</div></div><div class="stat pending"><div class="n">%d</div><div class="l">Pending</div></div><div class="stat confirmed"><div class="n">%d</div><div class="l">Confirmed</div></div><div class="stat unsubscribed"><div class="n">%d</div><div class="l">Unsubscribed</div></div></div>' ||
    '%s%s%s%s%s%s' ||
    '<section class="panel"><details class="collapsible"><summary class="panel-h2">Subscribers <span class="count-badge">(%d)</span></summary><table class="subscribers"><thead><tr><th>Name</th><th>Email</th><th>Status</th><th>Subscribed</th><th>Confirmed</th><th>Last Digest Sent</th><th>Actions</th></tr></thead><tbody>%s</tbody></table></details></section>' ||
    '<p class="refreshed">Refreshed %s</p>' ||
    '</main>' ||
    -- Every admin action now redirects back here (HTML/JS-level, not a
    -- real HTTP 3xx -- see the admin_action dispatcher''s own comment for
    -- why) instead of showing a separate "here''s what happened" page.
    -- This is what shows that result on landing: read admin_msg from the
    -- query string once, render it as a dismissible banner, then strip it
    -- from the URL so a reload or bookmark doesn''t keep re-showing it.
    '<script>(function(){var m=new URLSearchParams(location.search).get("admin_msg");if(!m)return;var slot=document.getElementById("admin-banner-slot");if(!slot)return;var b=document.createElement("div");b.className="admin-banner";var t=document.createElement("span");t.textContent=m;var x=document.createElement("button");x.type="button";x.textContent="Dismiss";x.addEventListener("click",function(){b.remove();});b.appendChild(t);b.appendChild(x);slot.appendChild(b);try{history.replaceState(null,"",location.pathname);}catch(e){}})();</script>' ||
    '<script>(function(){var b=document.querySelector("[data-theme-toggle]");if(!b)return;function cur(){var e=document.documentElement.getAttribute("data-theme");if(e==="dark"||e==="light")return e;return window.matchMedia&&window.matchMedia("(prefers-color-scheme: dark)").matches?"dark":"light";}b.setAttribute("aria-checked",cur()==="dark"?"true":"false");b.addEventListener("click",function(){var n=cur()==="dark"?"light":"dark";document.documentElement.setAttribute("data-theme",n);b.setAttribute("aria-checked",n==="dark"?"true":"false");try{window.localStorage.setItem("weblog-dashboard-theme",n);}catch(e){}});})();</script>' ||
    -- Post Tags & Pinning: search, sort (pinned posts first, then newest,
    -- oldest or title) and 25 rows a page. The query, sort and page are
    -- kept for the browser tab, so a Pin or Save -- which reloads the
    -- dashboard -- lands back on the same page.
    '<script>(function(){var tb=document.querySelector("#post-table tbody");if(!tb)return;var rows=Array.prototype.slice.call(tb.querySelectorAll("tr.post-row"));var f=document.getElementById("post-filter"),s=document.getElementById("post-sort"),lab=document.getElementById("post-page-label"),cnt=document.getElementById("post-count"),pager=document.getElementById("post-pager");var per=25,page=1,K="weblog-dashboard-posts";try{var st=JSON.parse(sessionStorage.getItem(K)||"{}");if(st.q)f.value=st.q;if(st.s)s.value=st.s;if(st.p)page=st.p;}catch(e){}' ||
    'function key(r,m){return (m==="az"||m==="za")?(r.getAttribute("data-title")||"").toLowerCase():(r.getAttribute("data-mod")||"");}' ||
    'function render(){var q=f.value.trim().toLowerCase(),m=s.value;var list=rows.filter(function(r){return !q||((r.getAttribute("data-title")||"")+" "+(r.getAttribute("data-name")||"")).toLowerCase().indexOf(q)>=0;});list.sort(function(a,b){var pa=+a.getAttribute("data-pinned"),pb=+b.getAttribute("data-pinned");if(pa!==pb)return pb-pa;var ka=key(a,m),kb=key(b,m),c=ka<kb?-1:(ka>kb?1:0);return (m==="new"||m==="za")?-c:c;});' ||
    'var pages=Math.max(1,Math.ceil(list.length/per));if(page>pages)page=pages;if(page<1)page=1;rows.forEach(function(r){r.hidden=true;});list.forEach(function(r){tb.appendChild(r);});list.slice((page-1)*per,page*per).forEach(function(r){r.hidden=false;});' ||
    'cnt.textContent=(q?list.length+" of ":"")+rows.length+" posts";lab.textContent="Page "+page+" of "+pages;pager.querySelector("[data-page=prev]").disabled=page<=1;pager.querySelector("[data-page=next]").disabled=page>=pages;try{sessionStorage.setItem(K,JSON.stringify({q:f.value,s:m,p:page}));}catch(e){}}' ||
    'f.addEventListener("input",function(){page=1;render();});s.addEventListener("change",function(){page=1;render();});pager.addEventListener("click",function(e){var b=e.target.closest("button");if(!b||b.disabled)return;page+=b.getAttribute("data-page")==="next"?1:-1;render();});render();})();</script>' ||
    '</body></html>',
    dash_total, dash_pending, dash_confirmed, dash_unsubscribed, analytics_html, controls_html, email_config_html, email_templates_html, import_html, tag_schedule_html, dash_total, dash_rows, cast (now () as varchar));

  stream := string_output ();
  http (html, stream);
  DB.DBA.DAV_DELETE_INT (coll || 'dashboard.html', 1, null, null, 0);
  DB.DBA.DAV_DELETE_INT (admin_coll || 'dashboard.html', 1, null, null, 0);
  -- Owner = the collection's admin, group = WEBLOG_OPERATOR (by numeric
  -- U_ID -- a role NAME here silently stores RES_GROUP = -12), no world
  -- bits: owner and role members can read/write, anonymous gets 401.
  rc := DB.DBA.DAV_RES_UPLOAD_STRSES_INT (admin_coll || 'dashboard.html', stream, 'text/html', '110110000N', admin_user, operator_gid, null, null, 0);
  if (rc < 0)
    signal ('42000', sprintf ('DAV upload failed for dashboard.html, rc=%d', rc));
  -- Re-assert owner/group/perms explicitly: confirmed live on a real
  -- instance that the perms argument above did NOT take effect (RES_PERMS
  -- came back as a plain default '110100100' -- rw-r--r--, WORLD-READABLE --
  -- instead of the requested '110110000' -- no world access at all). Unlike
  -- index.vsp (where the same silent reset broke execution), a reset here
  -- is a direct exposure of subscriber names/emails, so it is re-applied
  -- unconditionally rather than only fixed after the fact.
  {
    declare admin_owner_uid int;
    admin_owner_uid := (select U_ID from DB.DBA.SYS_USERS where U_NAME = admin_user);
    if (admin_owner_uid is not null)
      update WS.WS.SYS_DAV_RES set RES_OWNER = admin_owner_uid, RES_GROUP = operator_gid, RES_PERMS = '110110000N' where RES_FULL_PATH = admin_coll || 'dashboard.html';
  }
  return sprintf ('{"ok":true,"total":%d,"pending":%d,"confirmed":%d,"unsubscribed":%d}', dash_total, dash_pending, dash_confirmed, dash_unsubscribed);
}
;

CREATE PROCEDURE DB.DBA.WEBLOG_DASHBOARD_SCHEDULE_REFRESH
  (
    IN event_name VARCHAR,
    IN dav_collection VARCHAR,
    IN interval_minutes INTEGER := 5
  )
{
  declare sql_text VARCHAR;

  if (event_name is null or trim (event_name) = '')
    SIGNAL ('22023', 'event_name is required');
  if (interval_minutes is null or interval_minutes < 1)
    interval_minutes := 5;
  if (strstr (dav_collection, chr (39)) is not null)
    SIGNAL ('22023', 'dav_collection must not contain single quote');

  sql_text := sprintf ('DB.DBA.WEBLOG_DASHBOARD_REFRESH (''%s'')', dav_collection);

  INSERT REPLACING DB.DBA.SYS_SCHEDULED_EVENT (SE_NAME, SE_START, SE_INTERVAL, SE_SQL)
  VALUES (event_name, now (), interval_minutes, sql_text);

  return sprintf ('{"ok":true,"event":"%V","interval_minutes":%d,"sql":"%V"}', event_name, interval_minutes, sql_text);
}
;

CREATE PROCEDURE DB.DBA.WEBLOG_DASHBOARD_UNSCHEDULE_REFRESH (IN event_name VARCHAR)
{
  DELETE FROM DB.DBA.SYS_SCHEDULED_EVENT WHERE SE_NAME = event_name;
  return sprintf ('{"ok":true,"event":"%V","removed":true}', event_name);
}
;

-- Usage: subscribe/confirm/unsubscribe are normally driven by index.vsp's
-- ?nl_action= dispatcher, but can be invoked directly for testing:
-- SELECT DB.DBA.WEBLOG_NEWSLETTER_SUBSCRIBE ('/DAV/home/dba/weblog-test/', 'someone@example.org', 'GB', 'http://localhost:8890');
-- SELECT DB.DBA.WEBLOG_NEWSLETTER_SEND_DIGEST ('/DAV/home/dba/weblog-test/');
--
-- Usage: schedule the weekly digest (default 10080 minutes).
-- SELECT DB.DBA.WEBLOG_NEWSLETTER_SCHEDULE_DIGEST ('weblog-test newsletter digest', '/DAV/home/dba/weblog-test/');
--
-- Usage: unschedule.
-- SELECT DB.DBA.WEBLOG_NEWSLETTER_UNSCHEDULE_DIGEST ('weblog-test newsletter digest');
--
-- Usage: refresh the admin dashboard immediately, then keep it fresh every 5 minutes.
-- SELECT DB.DBA.WEBLOG_DASHBOARD_REFRESH ('/DAV/home/dba/weblog-test/');
-- SELECT DB.DBA.WEBLOG_DASHBOARD_SCHEDULE_REFRESH ('weblog-test dashboard refresh', '/DAV/home/dba/weblog-test/');
--
-- Usage: unschedule the dashboard refresh.
-- SELECT DB.DBA.WEBLOG_DASHBOARD_UNSCHEDULE_REFRESH ('weblog-test dashboard refresh');
--
-- Usage: designate a different Virtuoso account as the dashboard admin
-- (default 'dba'; redeploys reset it to the deploying dav_user). That
-- account owns the admin collection's dashboard.html; members of the
-- WEBLOG_OPERATOR role can read it too:  grant WEBLOG_OPERATOR to <user>;
-- SELECT DB.DBA.DAV_PROP_SET ('/DAV/home/dba/weblog-test/', 'weblog:adminDavUser', 'dba', 'dba', (SELECT pwd_magic_calc (U_NAME, U_PASSWORD, 1) FROM DB.DBA.SYS_USERS WHERE U_NAME = 'dba'), 1);

-- ============================================================================
-- SECTION 2 of 2: templates/deploy-weblog-skinned.sql
-- ============================================================================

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

-- ============================================================================
-- PRE-FLIGHT BACKUP 1 of 2, part 2 -- RESTORE. Section 1 above just DROPped
-- and recreated WEBLOG_SUBSCRIBER (fresh and empty), after the backup step
-- near the top of this file archived whatever was in it. Every real
-- subscriber sat only in that timestamped backup table until this restore
-- step existed -- confirmed live 2026-09-24: re-running this file wiped a
-- genuinely confirmed subscriber out of the live table on every single
-- run, with no restore ever happening automatically, silently
-- accumulating orphaned WEBLOG_SUBSCRIBER_BACKUP_* tables instead (14 of
-- them from one day of repeated runs). This finds the most recently
-- created backup table (the one the pre-flight step just made, by
-- construction the same run) and inserts its rows straight back into the
-- freshly emptied live table. Best-effort and never fatal: a first-ever
-- install has no backup table to restore from, which is not an error.
create procedure DB.DBA.TMP_WEBLOG_UPGRADE_RESTORE_SUBSCRIBERS ()
{
  declare backup_table_name varchar;
  declare exit handler for sqlstate '*' { return 'Subscriber restore skipped (see comment above for why this is non-fatal).'; };
  -- Re-running only the second half of this file (a client that cuts the file off at
  -- WEBLOG_UPGRADE) must never put backup rows back on top of live ones.
  if (exists (select 1 from DB.DBA.WEBLOG_SUBSCRIBER))
    return 'Subscriber restore skipped: the live table already has subscribers.';
  backup_table_name := null;
  for (select top 1 "TABLE" as _t from SYS_COLS where "TABLE" like 'DB.DBA.WEBLOG_SUBSCRIBER_BACKUP_%' order by "TABLE" desc) do
    backup_table_name := _t;
  if (backup_table_name is null)
    return 'No WEBLOG_SUBSCRIBER_BACKUP_* table found -- nothing to restore (first-ever install).';
  exec (sprintf ('insert into DB.DBA.WEBLOG_SUBSCRIBER select * from %s', backup_table_name));
  return sprintf ('Restored WEBLOG_SUBSCRIBER from %s after Section 1 recreated it.', backup_table_name);
}
;
select DB.DBA.TMP_WEBLOG_UPGRADE_RESTORE_SUBSCRIBERS ();
drop procedure DB.DBA.TMP_WEBLOG_UPGRADE_RESTORE_SUBSCRIBERS;

-- ============================================================================
-- OPERATOR ROLE -- lets designated non-dba users (e.g. a WebID-TLS session
-- mapped to a specific SQL account) call the procedures this skill installs,
-- without granting them dba/superuser rights. Verified live 2026-09-23: a
-- WebID-TLS session that isn't dba and isn't the object owner gets
-- "SR186:SECURITY: No permission to execute procedure" calling any DB.DBA.WEBLOG_*
-- procedure by default -- Virtuoso does not auto-grant execute on a new
-- object to anyone but its owner/dba. Fully idempotent and safe to re-run:
-- the role is created once and reused, every DB.DBA.WEBLOG_% procedure
-- (the permanent library this skill installs -- newsletter, dashboard,
-- deploy, etc.) gets (re-)granted every run, so a procedure added by a
-- future template change is automatically covered on the next reinstall,
-- not just the ones that existed when the role was first created. Re-
-- granting membership to an already-member user is a harmless no-op. Runs
-- BEFORE the REDEPLOY block's own TMP_WEBLOG_UPGRADE_* helper procedures are
-- created below on purpose -- those are ephemeral (created, called, and
-- dropped within this same script run by the SAME privileged session that
-- is running this file), never called independently by a different,
-- less-privileged session the way the permanent WEBLOG_* library is, so
-- they have no standing need for a role grant.
--
-- ADDING ANOTHER DESIGNATED USER (besides kidehen): run, once, as dba:
--   grant WEBLOG_OPERATOR to <username>;
-- REMOVING ONE:
--   revoke WEBLOG_OPERATOR from <username>;
create procedure DB.DBA.TMP_WEBLOG_UPGRADE_GRANT_ROLE ()
{
  declare grant_note varchar;
  grant_note := '';
  {
    declare exit handler for sqlstate '*' { ; };
    exec ('create role WEBLOG_OPERATOR');
  }
  {
    declare pname varchar;
    for (select P_NAME as _p from DB.DBA.SYS_PROCEDURES where P_NAME like 'DB.DBA.WEBLOG\_%' escape '\\') do
    {
      pname := _p;
      {
        declare exit handler for sqlstate '*' { ; };
        exec (sprintf ('grant execute on %s to WEBLOG_OPERATOR', pname));
      }
    }
  }
  {
    -- The weblog's own admin user (weblog:adminDavUser, recorded by earlier
    -- deploys) joins the role, so a non-dba session -- e.g. a WebID-TLS login
    -- mapped to that account -- can run these procedures. Nothing to do for
    -- dba or on a first deploy. GRANT <role> TO <user> is NOT idempotent
    -- (verified live 2026-09-23): re-granting errors with "already has
    -- role", which __SQL_MESSAGE tells apart from a real failure.
    declare grant_user varchar;
    grant_user := '';
    {
      declare exit handler for sqlstate '*' { ; };
      grant_user := trim (DB.DBA.WEBLOG_DAV_GET_COLLECTION_PROP (aref (DB.DBA.TMP_WEBLOG_UPGRADE_TARGET (), 0), 'weblog:adminDavUser', ''));
    }
    if (grant_user = '' or lower (grant_user) = 'dba')
      grant_note := 'WEBLOG_OPERATOR role ready, granted on every WEBLOG_* procedure (no non-dba admin user recorded for the target to add).';
    else
    {
      declare exit handler for sqlstate '*'
      {
        if (__SQL_MESSAGE like '%already has role%')
          grant_note := sprintf ('WEBLOG_OPERATOR role ready, granted on every WEBLOG_* procedure; %s was already a member.', grant_user);
        else
          grant_note := sprintf ('(WEBLOG_OPERATOR role/procedure grants applied; adding %s failed -- %s -- run: grant WEBLOG_OPERATOR to <user>;)', grant_user, __SQL_MESSAGE);
      };
      exec (sprintf ('grant WEBLOG_OPERATOR to "%s"', grant_user));
      grant_note := sprintf ('WEBLOG_OPERATOR role ready, granted on every WEBLOG_* procedure, %s added as a member.', grant_user);
    }
  }
  {
    -- dba joins the role too. dba is the SQL superuser, but DAV enforces the
    -- dashboard file's owner/group/world bits for whoever logs in over HTTP,
    -- dba included: with the dashboard owned by another admin (on UB,
    -- kidehen) dba got 403 until it was a WEBLOG_OPERATOR member (verified
    -- locally 2026-09-28: 403 -> 200 -> 403 on grant/revoke).
    declare exit handler for sqlstate '*'
    {
      if (__SQL_MESSAGE not like '%already has role%')
        grant_note := concat (grant_note, sprintf (' (adding dba failed -- %s)', __SQL_MESSAGE));
    };
    exec ('grant WEBLOG_OPERATOR to dba');
    grant_note := concat (grant_note, ' dba added as a member.');
  }
  return grant_note;
}
;
commit work;
select DB.DBA.TMP_WEBLOG_UPGRADE_GRANT_ROLE ();
drop procedure DB.DBA.TMP_WEBLOG_UPGRADE_GRANT_ROLE;

-- ============================================================================
-- UPGRADE -- (re)deploys the TARGET set at the top of this file through
-- DB.DBA.WEBLOG_UPGRADE, which backs up the current index.vsp and
-- dashboard.html into DB.DBA.WEBLOG_UPGRADE_BACKUP (created on first use,
-- never dropped) before replacing them, and returns a JSON report of every
-- value it used and where each came from.
--
-- TO RESTORE index.vsp or dashboard.html from a WEBLOG_UPGRADE_BACKUP row
-- (find the row first -- select WUB_ID, WUB_RES_NAME, WUB_BACKED_UP_AT from
-- DB.DBA.WEBLOG_UPGRADE_BACKUP where WUB_DAV_COLLECTION = '<collection>'
-- order by WUB_BACKED_UP_AT desc), upload its content back with
-- DB.DBA.DAV_RES_UPLOAD_STRSES_INT ('<collection>index.vsp', <string_output
-- holding WUB_RES_CONTENT>, 'text/html', '111101101R', 'dav', 'dav', null,
-- null, 0) -- owner/group 'dav', or the .vsp is served as raw source.
-- ============================================================================
create procedure DB.DBA.TMP_WEBLOG_UPGRADE_RUN ()
{
  declare t any;
  t := DB.DBA.TMP_WEBLOG_UPGRADE_TARGET ();
  if (trim (t[0]) = '' or trim (t[1]) = '' or trim (t[2]) = '')
    return '{"ok":false,"reason":"Set the TARGET at the top of upgrade.sql (DAV collection, public host, public path) and run it again. The procedures were (re)installed; nothing was deployed."}';
  return DB.DBA.WEBLOG_UPGRADE (t[0], concat ('https:', '//', trim (t[1]), trim (t[2])), t[3], t[4],
    case when trim (t[5]) = '' then null else trim (t[5]) end,
    t[6], t[7], t[8], t[9], t[10], t[11]);
}
;
commit work;
-- The report can exceed isql's default display width; print it in full.
-- (isql only: Conductor's Interactive SQL answers "SR077: Bad option for
-- SET" here -- harmless, it shows the full report anyway.)
set blobs on;
select DB.DBA.TMP_WEBLOG_UPGRADE_RUN ();
drop procedure DB.DBA.TMP_WEBLOG_UPGRADE_RUN;
drop procedure DB.DBA.TMP_WEBLOG_UPGRADE_TARGET;
