# Gulfotel dashboard image

Gulfotel's customer-conversations dashboard (`app.gulfotel.online`). **It is based on
Chatwoot Community Edition** (https://github.com/chatwoot/chatwoot), MIT-licensed; Chatwoot's
LICENSE stays in the image.

`rebrand.rb` fills Chatwoot's missing Arabic (`ar-overrides/`, 3,839 texts translated for v4.19.0),
adds Arabic emails (`ar-mailers/`) and Arabic email subjects (`ar-subjects.json`), makes server pages
right-to-left in Arabic, removes every link and call to Chatwoot Inc., and renames the visible word "Chatwoot" (Arabic files → "غلفوتيل", others →
"Gulfotel") in translations and page/email templates and removes the widget "Powered by"
strip; the Dockerfile then rebuilds the front-end bundles.

`patches/` holds improvements first made for the Swiss Blue dashboard, made general for every hotel: agents who
belong to a team see only their team's chats (plus chats with no team yet, and their own); new staff start Online;
each message line takes its own direction (Arabic right, English left) with Right-to-left / Left-to-right buttons and
Cmd/Ctrl+Shift+R / L in the reply box; the chat list opens on "All"; the WhatsApp menu button reads «اختر من القائمة».
The new-account page's pick lists (job title, industry, source, language, time zone) are Arabic, and the sign-in
pages use the Gulfotel look (no emoji, no pixel band, cobalt buttons). Logos, brand name and links are
set in the dashboard's installation settings, not here.

`patches/jaras/` is the Jaras tickets page (board, ticket list, settings). `rebrand.rb` copies it into the
dashboard's own source before the bundles are built, adds its routes, its Arabic and English texts and a
«تذاكر جرس» menu item that shows only for accounts where Jaras is switched on. It reads `/jaras/api/*`, which
Caddy sends to the tools service (`gulfotel-tools`, `docs/jaras.md`).

## Signing in: the portal only

Nobody signs in on `app.gulfotel.online` itself. People open Midyaf from their card on the client portal
(`my.gulfotel.online`), which sends them to `/gulfotel/sso/enter` with a one-time ticket
(`patches/gulfotel_portal_sso.rb`, controller in `patches/gulfotel_portal_sso_controller.rb`).
Midyaf's own sign-in, sign-up and password pages and the super admin console's sign-in page send people to
the portal. Gulfotel staff who enter as the installation's super admin are also signed in to `/super_admin`
on the same trip. Signing out lands on the portal (installation setting `LOGOUT_REDIRECT_LINK`).

If the portal is down, a one-time link can still be made on the server:
`docker exec <rails container> bundle exec rails runner 'puts User.find_by!(email: "<email>").generate_sso_link'`
(the link works once, for a few minutes; never paste it anywhere shared).

## How a change goes live (auto-deploy)
- Work on `main`. Nothing there touches the live server.
- To release: `git push origin main:live` (or merge `main` into `live` on GitHub).
- GitHub builds and publishes `ghcr.io/dubaiincairo/gulfotel-dashboard:live` (~25 min).
  A failed build publishes nothing.
- The Gulfotel server checks that tag every 5 minutes (`gulfotel-autodeploy.timer`), swaps it
  in and runs the database migrations. Log: `/var/log/gulfotel-autodeploy.log`.
- Roll back: `git push -f origin <old-sha>:live`.

## Updating Chatwoot
After a version change, new or changed English texts will have no Arabic: re-run the extraction
(see `ar-overrides/README` in the Gulfotel notes) and translate only the new ones.
Change `CHATWOOT_VERSION` in the Dockerfile (and `PNPM_VERSION` to Chatwoot's
`packageManager`), check `rebrand.rb` still finds its targets, push to `main`, then push `main` to `live`.

## Server side
`server/` holds the copy installed on the Gulfotel server in `/opt/gulfotel-autodeploy/`
(`gulfotel-autodeploy.sh` + a systemd timer that runs it every 5 minutes). It deploys both this
dashboard and Wifada PMS. After changing it here, copy it to the server by hand; it is not
deployed automatically.

## Product name and logos

The dashboard is the Gulfotel product **Midyaf (مضياف)**. Every page shows the product name in
the page language (Arabic page: «مضياف», English page: "Midyaf") and its wordmark from
`patches/brand/` (served at `/gulfotel/`), with "بتقنية غلفوتيل / Powered by Gulfotel" and the
Gulfotel wordmark on the sign-in pages and in email footers. The installation name and logo
saved in the super admin are overridden by `patches/gulfotel_product_brand.rb`.
