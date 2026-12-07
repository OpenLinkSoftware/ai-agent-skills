-- ============================================================================
-- import-posts-from-weblog.sql -- load a weblog's posts from another Virtuoso
-- weblog into a local DAV collection. Run on the TARGET server (as dba).
--
-- Copies every post (.html/.md files directly in the source folder, as the weblog
-- lists them) and only the files those posts reference by a relative or
-- same-collection link (sub-folders included), keeping the source's
-- folder layout and modification dates (so post order matches). Categories and
-- the pinned post are read from the source weblog's public pages (its WebDAV
-- listing does not return their values). Subscribers, index.vsp and the admin
-- dashboard are NOT copied.
--
-- Safe to run again: a file already copied with the same source date is
-- skipped, so repeated runs finish a large load in batches and later runs pick
-- up new and changed posts. Edit the call at the bottom.
-- ============================================================================

create procedure DB.DBA.WLI_DECODE (in s varchar)
{
  declare v any;
  v := split_and_decode (concat ('x=', replace (s, '+', '%2B')));
  if (isvector (v) and length (v) > 1) return v[1];
  return s;
}
;

create procedure DB.DBA.WLI_URL (in origin varchar, in path varchar)
{
  return concat (origin, replace (sprintf ('%U', path), '%2F', '/'));
}
;

-- Every file below col_path on the source: path -> vector (size, last modified).
create procedure DB.DBA.WLI_LIST (in origin varchar, in col_path varchar, inout files any)
{
  declare queue, doc, nodes any;
  declare qi, i, guard integer;
  declare cur, body, href, mod, size varchar;
  queue := vector (col_path);
  qi := 0;
  while (qi < length (queue) and qi < 500)
  {
    cur := queue[qi];
    qi := qi + 1;
    body := DB.DBA.HTTP_CLIENT (url=>DB.DBA.WLI_URL (origin, cur), http_method=>'PROPFIND', http_headers=>'Depth: 1');
    if (__tag (body) = 185) body := string_output_string (body);
    doc := xtree_doc (body, 0);
    nodes := xpath_eval ('//*[local-name()="response"]', doc, 0);
    for (i := 0; i < length (nodes); i := i + 1)
    {
      href := cast (xpath_eval ('string(*[local-name()="href"])', nodes[i]) as varchar);
      if (href like 'http%') href := regexp_replace (href, '^https?://[^/]+', '');
      href := DB.DBA.WLI_DECODE (href);
      if (subseq (href, 0, length (col_path)) <> col_path or href = cur) goto next_node;
      if (subseq (href, length (href) - 1) = '/')
        queue := vector_concat (queue, vector (href));
      else
      {
        mod := cast (xpath_eval ('string(.//*[local-name()="getlastmodified"])', nodes[i]) as varchar);
        size := cast (xpath_eval ('string(.//*[local-name()="getcontentlength"])', nodes[i]) as varchar);
        dict_put (files, href, vector (atoi (size), mod));
      }
    next_node: ;
    }
  }
}
;

-- A post is an .html/.md file directly in the weblog folder, as the weblog itself
-- lists them; anything in a sub-folder is only ever a post's asset.
create procedure DB.DBA.WLI_IS_POST (in path varchar, in src_col varchar)
{
  declare name varchar;
  name := subseq (path, strrchr (path, '/') + 1);
  if (path <> concat (src_col, name)) return 0;
  if (name like '._%' or name = 'index.vsp' or name = 'dashboard.html') return 0;
  if (lower (name) like '%.html' or lower (name) like '%.md') return 1;
  return 0;
}
;

create procedure DB.DBA.WLI_ENSURE_COL (in path varchar, in owner varchar)
{
  declare parts any;
  declare p varchar;
  declare i, rc integer;
  parts := split_and_decode (trim (path, '/'), 0, '\0\0/');
  p := '/';
  for (i := 0; i < length (parts); i := i + 1)
  {
    p := concat (p, parts[i], '/');
    if (DB.DBA.DAV_SEARCH_ID (p, 'C') < 0)
    {
      rc := DB.DBA.DAV_COL_CREATE_INT (p, '110100100R', owner, 'dav', null, null, 1, 0, 1);
      if (rc < 0) signal ('22023', sprintf ('cannot create collection %s (rc=%d)', p, rc));
    }
  }
}
;

-- Copy one file. Returns 1 copied, 0 already there.
create procedure DB.DBA.WLI_COPY (in origin varchar, in src_col varchar, in dst_col varchar, in path varchar, in lastmod varchar, in owner varchar)
{
  declare dst, rel, name, ext, ctype, text varchar;
  declare body, ses any;
  declare mdt datetime;
  declare rc integer;
  rel := subseq (path, length (src_col));
  dst := concat (dst_col, rel);
  mdt := http_string_date (lastmod);
  if (exists (select 1 from WS.WS.SYS_DAV_RES where RES_FULL_PATH = dst and RES_MOD_TIME = mdt))
    return 0;
  body := DB.DBA.HTTP_CLIENT (url=>DB.DBA.WLI_URL (origin, path));
  DB.DBA.WLI_ENSURE_COL (subseq (dst, 0, strrchr (dst, '/') + 1), owner);
  name := subseq (rel, coalesce (strrchr (rel, '/') + 1, 0));
  ext := lower (subseq (name, coalesce (strrchr (name, '.') + 1, 0)));
  ctype := case ext when 'html' then 'text/html' when 'md' then 'text/markdown' else DB.DBA.DAV_GUESS_MIME_TYPE_BY_NAME (name) end;
  if (ctype is null) ctype := 'application/octet-stream';
  if (__tag (body) = 185)
    ses := body;
  else
  {
    -- Links that name the source collection by path would point nowhere here.
    if ((ext = 'html' or ext = 'md') and strstr (body, src_col) is not null)
    {
      text := replace (body, concat ('"', src_col), concat ('"', dst_col));
      body := text;
    }
    ses := string_output ();
    http (body, ses);
  }
  rc := DB.DBA.DAV_RES_UPLOAD_STRSES_INT (dst, ses, ctype, '110100100R', owner, 'dav', null, null, 0);
  if (rc < 0) signal ('22023', sprintf ('upload failed rc=%d', rc));
  update WS.WS.SYS_DAV_RES set RES_MOD_TIME = mdt where RES_FULL_PATH = dst;
  return 1;
}
;

-- Turn a link found in a post into a source path, or NULL when it points elsewhere.
create procedure DB.DBA.WLI_RESOLVE (in lnk varchar, in folder varchar, in origin varchar, in src_col varchar)
{
  declare r, p varchar;
  declare parts, kept any;
  declare i, q integer;
  r := trim (replace (lnk, '&amp;', '&'));
  if (r like '?raw=%') r := subseq (r, 5);
  q := strchr (r, '?'); if (q is not null) r := subseq (r, 0, q);
  q := strchr (r, '#'); if (q is not null) r := subseq (r, 0, q);
  if (r = '' or r like 'data:%' or r like 'mailto:%' or r like 'javascript:%' or r like '//%') return null;
  if (subseq (r, 0, length (origin)) = origin) r := subseq (r, length (origin));
  if (r like 'http:%' or r like 'https:%') return null;
  if (r like '/%')
  {
    if (subseq (r, 0, length (src_col)) <> src_col) return null;
    return DB.DBA.WLI_DECODE (r);
  }
  parts := split_and_decode (concat (folder, DB.DBA.WLI_DECODE (r)), 0, '\0\0/');
  kept := vector ();
  for (i := 0; i < length (parts); i := i + 1)
  {
    p := parts[i];
    if (p = '..') { if (length (kept) > 0) kept := subseq (kept, 0, length (kept) - 1); }
    else if (p <> '' and p <> '.') kept := vector_concat (kept, vector (p));
  }
  p := '';
  for (i := 0; i < length (kept); i := i + 1) p := concat (p, '/', kept[i]);
  if (subseq (p, 0, length (src_col)) <> src_col) return null;
  return p;
}
;

-- Source paths of the files one stored post refers to.
create procedure DB.DBA.WLI_REFS (in dst varchar, in src_path varchar, in origin varchar, in src_col varchar, inout files any, inout wanted any)
{
  declare content, folder, target varchar;
  declare pos any;
  declare ofs, guard integer;
  content := '';
  for (select blob_to_string (subseq (RES_CONTENT, 0, case when length (RES_CONTENT) > 3000000 then 3000000 else length (RES_CONTENT) end)) as _c
         from WS.WS.SYS_DAV_RES where RES_FULL_PATH = dst) do content := _c;
  folder := subseq (src_path, 0, strrchr (src_path, '/') + 1);
  ofs := 0; guard := 0;
  while (guard < 4000)
  {
    pos := regexp_parse ('(?i)["''(=]([^"''()<>=[:space:]]+[.](?:png|jpe?g|gif|svg|webp|avif|ico|mp4|webm|mov|mp3|wav|m4a|ogg|vtt|css|js|json|jsonld|ttl|nt|rdf|csv|pdf|txt|woff2?|ttf|zip|html|md)(?:[?#][^"''()<>[:space:]]*)?)["'')]', content, ofs);
    if (pos is null) return;
    target := DB.DBA.WLI_RESOLVE (subseq (content, pos[2], pos[3]), folder, origin, src_col);
    if (target is not null and dict_get (files, target) is not null)
      dict_put (wanted, target, 1);
    ofs := pos[1] - 1;
    guard := guard + 1;
  }
}
;

-- Categories and pin, from the source weblog's public pages.
create procedure DB.DBA.WLI_FACETS (in weblog_url varchar, in dst_col varchar, inout src_names any)
{
  declare front, page, cat, name, link, pinned varchar;
  declare cats, per_post, pos, keys any;
  declare ofs, off2, i, rc, tagged integer;
  front := DB.DBA.HTTP_CLIENT (url=>weblog_url);
  if (__tag (front) = 185) front := string_output_string (front);
  cats := dict_new (31);
  ofs := 0;
  while ((pos := regexp_parse ('[?]category=([^"&]+)(?:&amp;|&)q=', front, ofs)) is not null)
  {
    cat := DB.DBA.WLI_DECODE (subseq (front, pos[2], pos[3]));
    if (cat <> 'WebDAV Published Documents') dict_put (cats, cat, subseq (front, pos[2], pos[3]));
    ofs := pos[1];
  }
  per_post := dict_new (2000);
  keys := dict_list_keys (cats, 0);
  for (i := 0; i < length (keys); i := i + 1)
  {
    page := DB.DBA.HTTP_CLIENT (url=>concat (weblog_url, '?category=', dict_get (cats, keys[i])));
    if (__tag (page) = 185) page := string_output_string (page);
    off2 := 0;
    while ((pos := regexp_parse ('[?]post=([^"&]+)', page, off2)) is not null)
    {
      name := DB.DBA.WLI_DECODE (subseq (page, pos[2], pos[3]));
      cat := dict_get (per_post, name, '');
      if (strstr (concat (';', cat, ';'), concat (';', keys[i], ';')) is null)
        dict_put (per_post, name, case when cat = '' then keys[i] else concat (cat, ';', keys[i]) end);
      off2 := pos[1];
    }
  }
  tagged := 0;
  keys := dict_list_keys (per_post, 0);
  for (i := 0; i < length (keys); i := i + 1)
  {
    for (select top 1 RES_FULL_PATH as _p from WS.WS.SYS_DAV_RES
          where RES_NAME = keys[i] and RES_FULL_PATH like concat (dst_col, '%') order by length (RES_FULL_PATH)) do
    {
      rc := DB.DBA.DAV_PROP_SET_INT (_p, 'schema:category', dict_get (per_post, keys[i]), null, null, 0, 0, 1);
      tagged := tagged + 1;
    }
  }
  pinned := regexp_substr ('(?is)class="post embedded pinned">.*?class="post-permalink" href="([^"]+)"', front, 1);
  if (pinned is not null)
  {
    name := DB.DBA.WLI_DECODE (subseq (pinned, strrchr (pinned, '/') + 1));
    for (select top 1 RES_FULL_PATH as _p from WS.WS.SYS_DAV_RES
          where RES_NAME = name and RES_FULL_PATH like concat (dst_col, '%') order by length (RES_FULL_PATH)) do
      rc := DB.DBA.DAV_PROP_SET_INT (_p, 'schema:position', '1', null, null, 0, 0, 1);
  }
  return sprintf ('categories=%d tagged_posts=%d pinned=%s', length (dict_list_keys (cats, 0)), tagged, coalesce (name, '-'));
}
;

-- The importer. source_weblog is the source's public page, source_collection
-- its DAV path. max_files bounds how many files one run downloads (0 = all);
-- run again until the report says remaining=0.
create procedure DB.DBA.WEBLOG_IMPORT_FROM_WEBLOG
  (in source_weblog varchar, in source_collection varchar, in target_collection varchar,
   in owner varchar := 'dba', in dry_run integer := 1, in max_files integer := 150)
{
  declare origin, src, dst, report, errors, facets, p varchar;
  declare files, wanted, done_files, keys, info, post_names any;
  declare i, n_posts, copied, skipped, failed, remaining, rc, phase integer;
  declare total_bytes double precision;

  origin := regexp_substr ('^(https?://[^/]+)', source_weblog, 1);
  if (origin is null) signal ('22023', 'source_weblog must be an http(s) URL');
  src := source_collection; if (subseq (src, length (src) - 1) <> '/') src := concat (src, '/');
  dst := target_collection; if (subseq (dst, length (dst) - 1) <> '/') dst := concat (dst, '/');
  if (not exists (select 1 from DB.DBA.SYS_USERS where U_NAME = owner and U_IS_ROLE = 0))
    signal ('22023', sprintf ('no such user: %s', owner));

  files := dict_new (4000);
  DB.DBA.WLI_LIST (origin, src, files);
  keys := dict_list_keys (files, 0);
  n_posts := 0; total_bytes := 0;
  for (i := 0; i < length (keys); i := i + 1)
    if (DB.DBA.WLI_IS_POST (keys[i], src))
    {
      n_posts := n_posts + 1;
      total_bytes := total_bytes + aref (dict_get (files, keys[i]), 0);
    }
  if (n_posts = 0) signal ('22023', 'no posts found in the source collection');

  if (dry_run <> 0)
    return sprintf ('DRY RUN: source reachable. files=%d posts=%d (%d MB of posts). Target %s %s. Nothing written.',
      length (keys), n_posts, cast (total_bytes / 1000000 as integer), dst,
      case when DB.DBA.DAV_SEARCH_ID (dst, 'C') < 0 then 'does not exist and will be created'
           else sprintf ('exists with %d file(s)', (select count (*) from WS.WS.SYS_DAV_RES where RES_FULL_PATH like concat (dst, '%'))) end);

  DB.DBA.WLI_ENSURE_COL (dst, owner);
  copied := 0; skipped := 0; failed := 0; remaining := 0; errors := '';
  wanted := dict_new (2000);
  done_files := dict_new (2000);

  -- phase 1: posts; phase 2: the files they refer to; phase 3: the files that
  -- referenced pages refer to in turn (a post that links to a page with media)
  for (phase := 1; phase <= 3; phase := phase + 1)
  {
    if (phase > 1) keys := dict_list_keys (wanted, 0);
    for (i := 0; i < length (keys); i := i + 1)
    {
      p := keys[i];
      if (phase = 1 and not DB.DBA.WLI_IS_POST (p, src)) goto next_file;
      if (phase > 1 and DB.DBA.WLI_IS_POST (p, src)) goto next_file;
      if (phase = 3 and dict_get (done_files, p) is not null) goto next_file;
      info := dict_get (files, p);
      if (exists (select 1 from WS.WS.SYS_DAV_RES where RES_FULL_PATH = concat (dst, subseq (p, length (src))) and RES_MOD_TIME = http_string_date (info[1])))
        skipped := skipped + 1;
      else if (max_files > 0 and copied + failed >= max_files)
      {
        remaining := remaining + 1;
        goto next_file;
      }
      else
      {
        declare exit handler for sqlstate '*'
        {
          failed := failed + 1;
          if (length (errors) < 900) errors := concat (errors, ' | ', p, ': ', subseq (__SQL_MESSAGE, 0, 120));
          rollback work;
          goto next_file;
        };
        rc := DB.DBA.WLI_COPY (origin, src, dst, p, info[1], owner);
        if (rc = 1) copied := copied + 1; else skipped := skipped + 1;
        commit work;
      }
      if (phase > 1) dict_put (done_files, p, 1);
      if (phase = 1 or lower (p) like '%.html')
        DB.DBA.WLI_REFS (concat (dst, subseq (p, length (src))), p, origin, src, files, wanted);
    next_file: ;
    }
  }

  facets := 'skipped until the copy is complete';
  if (remaining = 0)
  {
    declare exit handler for sqlstate '*' { facets := concat ('FAILED: ', __SQL_MESSAGE); goto done; };
    facets := DB.DBA.WLI_FACETS (source_weblog, dst, post_names);
    commit work;
  }
done:
  report := sprintf ('posts_at_source=%d referenced_files=%d copied=%d already_there=%d failed=%d remaining=%d; %s',
    n_posts, length (dict_list_keys (wanted, 0)), copied, skipped, failed, remaining, facets);
  if (errors <> '') report := concat (report, ' ERRORS:', errors);
  return report;
}
;

-- ---------------------------------------------------------------- EDIT AND RUN
-- Start with dry_run = 1. Then set it to 0 and repeat until remaining=0.
--   (source weblog page, source collection, target collection, owner, dry_run, max_files)
select DB.DBA.WEBLOG_IMPORT_FROM_WEBLOG ('https://linkeddata.uriburner.com/weblog/', '/DAV/demos/daas/',
                                         '/DAV/home/dba/imported-blog/', 'dba', 1, 150);
