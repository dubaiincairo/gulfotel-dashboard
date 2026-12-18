<script setup>
// Jaras (جَرَس) inside Midyaf: the board (figures), the ticket list and the settings of the tickets tool.
// Built from Midyaf's own components, so it follows the dashboard's look, dark mode and page direction.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { useAlert } from 'dashboard/composables';

import Button from 'dashboard/components-next/button/Button.vue';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';

import JarasAPI, { useJarasEnabled } from './api';
import JarasBoard from './JarasBoard.vue';
import JarasTickets from './JarasTickets.vue';
import JarasSettings from './JarasSettings.vue';

const props = defineProps({
  tab: { type: String, default: 'board' },
});

const { t, locale } = useI18n();
const route = useRoute();
const router = useRouter();
const { isAdmin } = useAdmin();
const { check, isEnabled } = useJarasEnabled();

const accountId = computed(() => Number(route.params.accountId));
const lang = computed(() => (String(locale.value).startsWith('ar') ? 'ar' : 'en'));

const me = ref(null);
const state = ref('loading'); // loading | ready | off | error

const load = async () => {
  state.value = 'loading';
  check(accountId.value);
  try {
    me.value = await JarasAPI.me(accountId.value);
    state.value = 'ready';
  } catch (error) {
    state.value = error.status === 404 ? 'off' : 'error';
    if (error.status !== 404) useAlert(t('JARAS.ERROR'));
  }
};
watch(accountId, load, { immediate: true });

const tabs = computed(() => [
  { key: 'board', label: t('JARAS.TABS.BOARD'), route: 'jaras_board' },
  { key: 'tickets', label: t('JARAS.TABS.TICKETS'), route: 'jaras_tickets' },
  ...(isAdmin.value
    ? [
        {
          key: 'settings',
          label: t('JARAS.TABS.SETTINGS'),
          route: 'jaras_settings',
        },
      ]
    : []),
]);
const activeTabIndex = computed(() =>
  Math.max(
    0,
    tabs.value.findIndex(item => item.key === props.tab)
  )
);
const onTabChanged = tab => {
  router.push({ name: tab.route, params: { accountId: accountId.value } });
};

const newTicketUrl = computed(
  () => `/jaras/?account=${accountId.value}&lang=${lang.value}`
);
const openNewTicket = () => {
  window.open(newTicketUrl.value, '_blank', 'noopener');
};
</script>

<template>
  <section class="flex flex-col w-full h-full overflow-hidden bg-n-surface-1">
    <header class="px-6">
      <div class="w-full max-w-5xl mx-auto">
        <div class="flex items-start justify-between w-full gap-4 pt-6 pb-4">
          <div class="flex flex-col gap-2 min-w-0">
            <span class="text-heading-1 text-n-slate-12 min-h-10 flex items-center">
              {{ t('JARAS.TITLE') }}
            </span>
            <p class="mb-0 text-body-main text-n-slate-11">
              {{ t('JARAS.DESCRIPTION') }}
            </p>
          </div>
          <Button
            v-if="state === 'ready'"
            :label="t('JARAS.NEW_TICKET')"
            icon="i-lucide-plus"
            size="sm"
            class="flex-shrink-0"
            @click="openNewTicket"
          />
        </div>
        <TabBar
          v-if="state === 'ready'"
          :tabs="tabs"
          :initial-active-tab="activeTabIndex"
          @tab-changed="onTabChanged"
        />
      </div>
    </header>
    <main class="flex-1 px-6 overflow-y-auto">
      <div class="w-full max-w-5xl mx-auto py-6">
        <div
          v-if="state === 'loading'"
          class="flex items-center justify-center py-20 text-n-slate-11"
        >
          <Spinner />
        </div>
        <div
          v-else-if="state === 'off' || (state === 'error' && !isEnabled(accountId))"
          class="flex flex-col items-center gap-2 py-20 text-center"
        >
          <span class="text-heading-2 text-n-slate-12">
            {{ state === 'off' ? t('JARAS.OFF.TITLE') : t('JARAS.ERROR') }}
          </span>
          <p v-if="state === 'off'" class="mb-0 text-body-main text-n-slate-11">
            {{ t('JARAS.OFF.TEXT') }}
          </p>
          <Button
            v-else
            :label="t('JARAS.RETRY')"
            size="sm"
            slate
            faded
            @click="load"
          />
        </div>
        <div
          v-else-if="state === 'error'"
          class="flex flex-col items-center gap-3 py-20 text-center"
        >
          <span class="text-heading-2 text-n-slate-12">
            {{ t('JARAS.ERROR') }}
          </span>
          <Button :label="t('JARAS.RETRY')" size="sm" slate faded @click="load" />
        </div>
        <template v-else>
          <JarasBoard
            v-if="tab === 'board'"
            :account-id="accountId"
            :lang="lang"
          />
          <JarasTickets
            v-else-if="tab === 'tickets'"
            :account-id="accountId"
            :lang="lang"
            :me="me"
          />
          <JarasSettings
            v-else-if="tab === 'settings' && isAdmin"
            :account-id="accountId"
            :lang="lang"
          />
        </template>
      </div>
    </main>
  </section>
</template>
