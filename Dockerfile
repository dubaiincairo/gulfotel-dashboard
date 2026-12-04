# Gulfotel dashboard image: Chatwoot Community Edition + Gulfotel rebrand.
# Built by .github/workflows/image.yml on every push to `live`.
# When Chatwoot is updated, change CHATWOOT_VERSION (and PNPM_VERSION to match
# Chatwoot's package.json "packageManager"), then push to `live`.
ARG CHATWOOT_VERSION=v4.19.0-ce
FROM chatwoot/chatwoot:${CHATWOOT_VERSION}
ARG PNPM_VERSION=10.2.0

# rebrand.rb + Arabic translations (ar-overrides/), Arabic emails (ar-mailers/), email subjects.
COPY . /tmp/gulfotel
RUN ruby /tmp/gulfotel/rebrand.rb && rm -rf /tmp/gulfotel

# The runtime image has node but no npm/corepack: fetch the static pnpm binary.
RUN wget -qO /usr/local/bin/pnpm "https://github.com/pnpm/pnpm/releases/download/v${PNPM_VERSION}/pnpm-linuxstatic-x64" \
 && chmod +x /usr/local/bin/pnpm && pnpm --version

# Rebuild the dashboard/widget bundles so the renamed translations ship.
RUN pnpm install --frozen-lockfile \
 && NODE_OPTIONS=--max-old-space-size=4096 SECRET_KEY_BASE=precompile_placeholder RAILS_LOG_TO_STDOUT=enabled bundle exec rake assets:precompile \
 && rm -rf node_modules tmp/cache /root/.cache /root/.local/share/pnpm /usr/local/bin/pnpm
