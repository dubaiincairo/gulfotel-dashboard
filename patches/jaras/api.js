// Jaras (جَرَس) inside Midyaf: calls to the Jaras service, which Caddy serves on this same address under /jaras/.
// The service knows who is asking from Midyaf's own sign-in cookie, so no token is handled here.
import { ref } from 'vue';

const call = async (
  path,
  accountId,
  { method = 'GET', body, query = {} } = {}
) => {
  const params = new URLSearchParams({ account: String(accountId), ...query });
  const response = await fetch(`/jaras/api/${path}?${params}`, {
    method,
    credentials: 'same-origin',
    headers: body ? { 'Content-Type': 'application/json' } : {},
    body: body ? JSON.stringify(body) : undefined,
  });
  let data = null;
  try {
    data = await response.json();
  } catch (e) {
    data = null;
  }
  if (!response.ok) {
    const error = new Error(data?.error || `jaras ${response.status}`);
    error.status = response.status;
    error.detail = data?.detail;
    throw error;
  }
  return data;
};

export default {
  me: accountId => call('me', accountId),
  report: (accountId, days) => call('report', accountId, { query: { days } }),
  tickets: (accountId, { status, branch, page }) =>
    call('tickets', accountId, {
      query: { status, page, ...(branch ? { branch } : {}) },
    }),
  settings: accountId => call('settings', accountId),
  saveSettings: (accountId, settings) =>
    call('settings', accountId, { method: 'PUT', body: { settings } }),
};

// Which accounts have Jaras (asked once per account, shared by the menu and the page).
const enabledByAccount = ref({});
const asked = {};

export const useJarasEnabled = () => {
  const check = accountId => {
    if (!accountId || asked[accountId]) return;
    asked[accountId] = true;
    call('enabled', accountId)
      .then(data => {
        enabledByAccount.value = {
          ...enabledByAccount.value,
          [accountId]: !!data?.enabled,
        };
      })
      .catch(() => {
        asked[accountId] = false;
      });
  };
  const isEnabled = accountId => enabledByAccount.value[accountId] === true;
  return { check, isEnabled };
};
