# Weblog From WebDAV

Turn a Virtuoso WebDAV collection of HTML or Markdown documents into a working weblog — feeds, search, categories, pinning, a password-protected admin dashboard, and an optional email newsletter — with no separate CMS or database.

## Overview

Point this skill at a WebDAV collection full of posts and it generates a self-contained `index.vsp` (the public weblog) plus a separate, non-public admin dashboard. Everything else — look and feel, the newsletter, email messages, category tags, pinned posts — is a **configuration modality**: a property you set on the collection, read at request time, changeable without a redeploy.

For the full technical reference (deploy modes, identity/auth options, VSP internals, gotchas found in production), see `SKILL.md`. This file covers the user-facing features.

## Quick Start: one file installs and upgrades

`templates/upgrade.sql` is the single file for a **fresh install** and for **every upgrade**. Edit its TARGET block at the top, then run it as `dba`:

```sql
create procedure DB.DBA.TMP_WEBLOG_UPGRADE_TARGET ()
{
  return vector (
    '/DAV/home/dba/my-weblog/',   -- DAV collection of posts (created if it doesn't exist)
    'example.org',                -- public host
    '/weblog/',                   -- public path
    0,                            -- allow_template_overwrite (see below)
    0,                            -- dry_run: 1 = print the plan, change nothing
    '',                           -- admin collection ('' = default)
    'My Weblog',                  -- title          } masthead: fill in for a fresh
    'A weblog powered by WebDAV.',-- tagline        } install; leave blank on an
    '', '', '', '');              -- tagline link / help tooltip } upgrade to keep it
}
;
```

```bash
isql <host>:<port> dba <password> upgrade.sql
```

It works the same from Conductor's Interactive SQL, which reports one harmless `SR077: Bad option for SET` near the end.

The run ends with a JSON report of every value it used and where each came from: `given` (the TARGET block), `recorded` (saved by an earlier deploy), `current index.vsp` (read from the live page), or `default`. Set `dry_run` to 1 first to see that plan without changing anything.

## Modalities

### Skins

Two built-in looks, switchable per request (`?skin=editorial`) or per collection (`weblog:skin`, the admin dashboard's Skin setting) — no redeploy needed:

- **classic** — sidebar archive + search/filter, a single embedded post.
- **editorial** — a large single-column hero post with a card-grid archive below.

Adding a new skin is a template change; see `references/skin-authoring-contract.md`.

### Admin dashboard

A separate, non-public collection (never inside the public blog folder, so it never inherits whatever makes the blog itself public) serves a password-protected dashboard at `{public path}-admin/` (e.g. `/weblog-admin/`), over HTTPS. It covers:

- **Trends & Analytics** — sign-ups and confirmations over the last 30 days, confirmation rate, 26-week charts (subscribers, sign-ups, posts), top countries and categories.
- **Subscribers** — the list, manual unsubscribe, and import (CSV, RDF, manual entry).
- **Delivery settings, Email Server Config, Email Templates** — see **Email messages** below.
- **Tagging & Scheduling** — per-post category and pin, digest and dashboard-refresh schedules.

Who can get in: the weblog's recorded admin user, members of the `WEBLOG_OPERATOR` role, `dba` (which `upgrade.sql` adds to that role), and — where VAL is installed — any identity a VAL ACL rule grants `oplacl:Write` on `urn:virtuoso:access:weblog:{DAV collection}` (a WebID, an OpenID Connect or OAuth account, a group). No shared secrets.

How they sign in: where VAL (the Virtuoso Authentication Layer) is installed, a browser is sent to VAL's own login page, with whatever methods that instance offers (SQL login, WebID-TLS, OpenID Connect, OAuth, ...), and comes back to the dashboard with a "Signed in as … · Sign out" bar. Scripts, and instances without VAL, use HTTP Digest against the Virtuoso accounts.

### Newsletter

Double opt-in email subscription, sent through the operator's own SMTP relay:

1. Enable it: `weblog:newsletterEnabled = 'true'`.
2. A **Subscribe** button appears next to RSS/Atom, opening an in-page dialog — visitors never leave the article they're reading. The dialog asks for an email and, optionally, a country from an ISO 3166-1 drop-down (stored as the 2-letter code, never free text).
3. New subscribers confirm by email before being added; digests (or immediate per-post sends) go out on a schedule you control from the dashboard.
4. Manual entry, CSV import, and RDF (`schema:Person`) import are available from the dashboard for bringing in an existing list; imported subscribers get a welcome email.

Set the sender (From name and address), the SMTP relay, and the base URL for email links in the dashboard's **Email Server Config**. The newsletter's tables and procedures are installed by `upgrade.sql`.

### Email messages

Every email — confirmation, welcome (for imported subscribers), unsubscribe notice, digest, and immediate per-post — uses one newsletter layout: a logo, the weblog's name once in the masthead, then the message or posts (serif title, subtitle, date and reading time, a "Read the full post" button), and a footer with an unsubscribe link. Each is sent as plain text plus HTML, built to render in Gmail, Outlook and Apple Mail.

**Post dates.** Posts are listed, filtered, counted and mailed by their publish date, recorded the first time the weblog sees them and kept when the file is re-uploaded. A `<meta property="article:published_time">` in the post sets it on first sight; the DAV property `weblog:datePublished` (`YYYY-MM-DD hh:mm:ss`) overrides it at any time. Renaming a file makes it a new post.

**Shared links.** A link to a post (`<route>?post=<file>`) carries that post's own metadata, not the weblog's generic title, so a link pasted into LinkedIn, X, Facebook, Slack or Mastodon shows the post's title, description, image and video. The page head gets the post's title and description, a canonical link, Open Graph and Twitter card tags (`summary_large_image` when there is an image) and `article:published_time`. The page carries the same description twice, as RDFa 1.1 in the page and as JSON-LD in the head, so a consumer of either gets the same graph: a `schema:BlogPosting` with its headline, description, date, URL, `sameAs` (the DAV document) and `isPartOf` (the weblog as a `schema:Blog`), with the image as a `schema:ImageObject` and the video as a `schema:VideoObject`. Everything is read from the post, and relative URLs are made absolute:

- **Image:** the post's `og:image`, `twitter:image` or JSON-LD image; otherwise its first real `<img>` (inline `data:` images and SVG are skipped, because platforms cannot fetch them); otherwise a `<video>` poster.
- **Video:** `og:video`, a `<video>` or `<source>` file, or a YouTube or Vimeo embed.
- **Title and description:** `og:title`, `twitter:title` or `<title>`; then `og:description`, `twitter:description`, the description meta tag or the `lede` paragraph.

`article:published_time`, the RDFa date and the JSON-LD date carry a UTC offset. Virtuoso stores a post's time without a zone, in the zone its own clock uses, which is not always where the server sits (many installations run on UTC; check with `select now();` against the real UTC time). If that clock is not UTC, set the collection property `weblog:timezone`: `UTC` (the default), a fixed offset such as `+05:30`, a European city such as `Europe/Amsterdam` (standard time plus one hour from the last Sunday of March to the last Sunday of October), or a US or Canadian city such as `America/New_York` (standard time plus one hour from the second Sunday of March to the first Sunday of November). For a server on fixed standard time all year, use a fixed offset such as `-05:00`. An unrecognised value is treated as UTC.

The weblog's front page carries site-level Open Graph tags. A post with no usable image is shared as a text card; adding an `og:image` to the post is the fix.

The public page carries a tab icon: OpenLink's favicon by default. Set the collection property `weblog:faviconUrl` to an image URL to use your own, or to `none` for no icon.

A digest carries at most the 10 newest unsent posts (a weblog that has never mailed anyone would otherwise send its whole archive in one message), shows a "N older posts" link for the rest, and stops adding posts before Gmail's roughly 102 KB clip point. Only a single-post email carries that post's own stylesheet.

- **Subscribe-form protection.** The public form accepts only POSTs from the form itself, and only plain, deliverable addresses: anything with spaces, quotes, brackets, line breaks or a second `@`, or at a reserved name such as `example.com` or `.test`, is refused before it is stored or mailed. The same address asked again within 15 minutes is not mailed again, and the reply is the same whether or not the address is already subscribed. Limits, counted from a send log that keeps only a salted hash of who asked and is purged after two days, stop a run of different addresses ("subscription bombing", which fills strangers' inboxes with mail from your sender): at most 3 confirmation emails an hour per visitor (`weblog:newsletterMaxConfirmPerSource`), 10 an hour per weblog (`weblog:newsletterMaxConfirmPerHour`) and 40 a day (`weblog:newsletterMaxConfirmPerDay`). When a weblog-wide limit trips, the admin gets one email an hour. Confirmation requests nobody confirms are deleted after 3 days (`weblog:newsletterPendingDays`), opportunistically and, if you schedule `WEBLOG_NEWSLETTER_SCHEDULE_PURGE`, daily. A hidden field catches bots. Bounces go to the SMTP envelope sender, which is the From address unless `weblog:newsletterBounceAddress` names a mailbox for them.
- **Templates.** The dashboard's **Email Templates** panel edits every email's subject, and the body of the confirmation, welcome and unsubscribe-notice emails (plus an optional digest intro). **Reset to Default** restores the built-in text. Separate paragraphs with a blank line; a line containing only a URL becomes a link.
- **Placeholders** in the welcome email: `{{NAME}}` and `{{FIRST_NAME}}` ("Subscriber" when no name was imported), `{{EMAIL}}`, `{{ADMIN_NAME}}` (the **Admin name** setting, else the sender name), `{{WEBLOG_TITLE}}`, `{{WEBLOG_URL}}`. `{{UNSUBSCRIBE_URL}}` is optional — every email carries an unsubscribe link anyway.
- **Per-import message.** Each import form (CSV, RDF, manual entry) has an optional "Welcome email for this import" subject and message, used for that batch only.
- **Logo.** **Logo image URL** in Email Server Config: blank shows OpenLink's logo, `none` shows no logo, anything else is your own image (PNG/JPEG/GIF — email clients don't show SVG).

### WebDAV Permalink

Every post view shows a **WebDAV Permalink** — the post's real, absolute URL on the underlying WebDAV collection — separate from the weblog's own `?post=` view URL. Useful for citing or bookmarking the actual resource rather than a query-string view of it.

### Feeds

RSS 2.0, Atom 1.0, and AtomPub are generated automatically from the same post list the weblog itself renders — no separate feed file to keep in sync.

### Category tags and pinning

Posts can carry a `schema:category` tag (shown as a filterable facet in the sidebar) and a pin (`schema:position`) to feature a post ahead of normal recency — both editable from the admin dashboard, or via `templates/register-weblog-pinning-tool.sql` for agent-driven pinning.

Categories can also be **derived from each post's content**: `scripts/publish_with_metadata.py` tags posts as it uploads them, and `templates/register-category-refresh-scheduler.sql` installs `WEBLOG_DAV_REFRESH_CATEGORIES`, which tags any post that has no category yet (run once, or on a schedule for posts copied in by other means). A post gets a label only when it is about that topic: a whole-word term in its title, meta description, or first heading, or one repeated at least 20 times in the visible text. A very large post (past 8 MB, such as a page with tens of MB of inline script) is read in 2 MB pieces, so it is judged on all of its visible text, and one post that cannot be read never stops the others from being tagged. Curated categories are never overwritten. Where a weblog already uses its own label set, automatic labels are renamed to the matching curated label (for example, "Knowledge Graphs" becomes "Knowledge Graphs & Linked Data"), so the two don't appear side-by-side as near-duplicate facets. Loading the file also runs the server's existing category jobs once, re-tagging posts whose labels were all assigned automatically.

The public page is **cached**. Each post's listed title is stored in `DB.DBA.WEBLOG_POST_TITLE_CACHE` until the post's file changes, so a page view no longer reads every post. Each built page (per host and query string) is stored in `DB.DBA.WEBLOG_PAGE_CACHE` and served while nothing on it has changed: no post added, edited or removed, and no category, pin, weblog setting or page template changed. Pages carry an `ETag` with `Cache-Control: no-cache`, so a browser revalidates each time and gets a quick `304 Not Modified` when its copy is current. Searches, feeds and form posts are not page-cached. The front page is also rebuilt in the background: a scheduled job (`weblog-page-cache-warm:<collection>`, registered by every deploy) checks every minute whether the cached front page is out of date, for example after a post was added, and if so requests it, so the first visitor after a change gets a cached page too. A post shown inside the weblog is loaded through `?raw=`, which rewrites its relative links so they keep working in the frame; that rewrite considers only files directly in the weblog folder and only names the post contains, is cached until the post or the folder's file list changes, and carries an `ETag` (a large post went from 1.1 s to 0.18 s for the first view after a change and about 0.01 s after that). On a copy of the URIBurner weblog (330 posts) a front-page view went from 0.51 s to 0.045 s. Both caches are emptied on every install.

## Upgrades are never destructive

Running `upgrade.sql` against an already-deployed weblog is always safe:

- **Settings are kept.** Every `weblog:*` setting — skin, newsletter and email configuration, templates, masthead, admin location — is preserved; only the page and dashboard are regenerated.
- **Backups first.** The current `index.vsp` and `dashboard.html` are copied into `DB.DBA.WEBLOG_UPGRADE_BACKUP`, and the subscriber table into a timestamped `WEBLOG_SUBSCRIBER_BACKUP_*` table, before anything is replaced. Restore steps are in the file's comments.
- **Hand-built pages are protected.** If the collection's `index.vsp` was not generated by this skill (for example, an older hand-authored template), the upgrade refuses to replace it. To migrate such a site, review the plan with `dry_run`, then set `allow_template_overwrite` to 1 for that one run: posts, categories, pins and existing `?post=`/`?q=`/`?category=`/`?feed=` URLs carry over, and the old masthead is read from the old page.
- **Dry run.** `dry_run = 1` shows exactly what would be deployed, and where each value came from, without changing anything.

## File Structure

```
weblog-from-webdav/
├── SKILL.md                              # Full technical reference
├── README.md                             # This file
├── templates/
│   ├── upgrade.sql                       # THE install/upgrade file (both templates below + backups)
│   ├── deploy-weblog-skinned.sql         # Engine: page, dashboard routes, WEBLOG_UPGRADE
│   ├── register-weblog-newsletter.sql    # Newsletter, email messages, dashboard
│   ├── register-weblog-pinning-tool.sql  # Agent-facing post pinning
│   ├── register-category-refresh-scheduler.sql  # Content-derived categories
│   ├── import-posts-from-weblog.sql      # Copy posts and referenced files from another weblog
│   ├── deploy-weblog-opl-site.sql        # Legacy fixed, single-site OpenLink-themed deploy
│   └── deploy-weblog-opl-site-facet.sql  # ...same, with facet support
├── references/                           # Deep-dive contracts (skins, facets, VSP internals)
└── scripts/
    ├── publish_with_metadata.py          # Post upload + content-derived schema:category
    └── validate_weblog_bundle.py         # Bundle marker checks
```

## Requirements

- A Virtuoso Server instance with WebDAV enabled and `isql` (or Conductor) access as `dba` — plain SQL, or WebID-TLS/mTLS.
- A WebDAV collection for the posts (HTML or Markdown); `upgrade.sql` creates it if its parent exists.
- For the newsletter: an SMTP relay reachable from the Virtuoso instance (set in Email Server Config, or the server's own default mail configuration), a From address, and the base URL for email links.

## Limitations

- Admin rights are per collection: the account in `weblog:adminDavUser`, members of the `WEBLOG_OPERATOR` role (which spans every weblog on the instance), `dba`, and VAL ACL grants on that collection's resource.
- WebID-TLS sign-in needs a TLS listener that asks for a client certificate.
- The newsletter's "immediate" and "digest" send modes cover most cases, but there is no per-subscriber send-time customization.
- Unsubscribes aren't timestamped, so the dashboard's subscriber trend can't subtract them.
- Feed and search results are scoped to the single WebDAV collection being served — this is not a multi-collection aggregator.

## Version

See `CHANGELOG.md` if present, or `SKILL.md` for the most recent verified-live changes.
