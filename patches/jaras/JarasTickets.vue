<script setup>
// The Jaras ticket list: open, late and closed tickets; a row opens the ticket's conversation.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';

import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import ComboBox from 'dashboard/components-next/combobox/ComboBox.vue';
import Label from 'dashboard/components-next/label/Label.vue';
import BaseTable from 'dashboard/components-next/table/BaseTable.vue';
import BaseTableRow from 'dashboard/components-next/table/BaseTableRow.vue';
import BaseTableCell from 'dashboard/components-next/table/BaseTableCell.vue';
import PaginationFooter from 'dashboard/components-next/pagination/PaginationFooter.vue';

import JarasAPI from './api';
import { hoursLabel, timeLabel } from './format';

const props = defineProps({
  accountId: { type: Number, required: true },
  lang: { type: String, default: 'ar' },
  me: { type: Object, default: null },
});

const { t } = useI18n();
const router = useRouter();

const STATUSES = ['open', 'late', 'closed', 'all'];
const status = ref('open');
const branch = ref('');
const page = ref(1);
const result = ref({ tickets: [], count: 0, perPage: 25 });
const isLoading = ref(true);

const statusTabs = computed(() =>
  STATUSES.map(key => ({
    key,
    label: t(`JARAS.TICKETS.FILTER.${key.toUpperCase()}`),
  }))
);
const activeStatus = computed(() => STATUSES.indexOf(status.value));

const branchOptions = computed(() =>
  (props.me?.branches ?? [])
    .filter(item => item.id)
    .map(item => ({ value: item.id, label: item.name }))
);

const load = async () => {
  isLoading.value = true;
  try {
    result.value = await JarasAPI.tickets(props.accountId, {
      status: status.value,
      branch: branch.value,
      page: page.value,
    });
  } catch (error) {
    useAlert(t('JARAS.ERROR'));
  } finally {
    isLoading.value = false;
  }
};
watch([status, branch], () => {
  page.value = 1;
});
watch([() => props.accountId, status, branch, page], load, {
  immediate: true,
});

const headers = computed(() => [
  t('JARAS.TICKETS.NUMBER'),
  t('JARAS.TICKETS.SUBJECT'),
  t('JARAS.BRANCH'),
  t('JARAS.PRIORITY'),
  t('JARAS.OPENED_BY'),
  t('JARAS.TICKETS.DEADLINE'),
  t('JARAS.TICKETS.STATUS'),
]);

const PRIORITY_COLOR = { urgent: 'ruby', high: 'amber', normal: 'slate' };
const STATUS_COLOR = { open: 'blue', late: 'ruby', closed: 'teal' };

const lookup = (list, key) => {
  const found = (list ?? []).find(item => item.key === key);
  return found ? found[props.lang] : '';
};
const priorityName = key => lookup(props.me?.priorities, key) || key;
const categoryName = key => lookup(props.me?.categories, key);

const now = () => Date.now();
const deadlineText = ticket => {
  if (ticket.status === 'closed') {
    return ticket.closedLate
      ? t('JARAS.TICKETS.CLOSED_LATE')
      : t('JARAS.TICKETS.CLOSED_ON_TIME');
  }
  const hours = (ticket.dueAt - now()) / 3_600_000;
  return hours >= 0
    ? t('JARAS.TICKETS.LEFT', { time: hoursLabel(hours, props.lang) })
    : t('JARAS.TICKETS.LATE_BY', { time: hoursLabel(hours, props.lang) });
};
const statusText = ticket =>
  t(`JARAS.TICKETS.STATE.${ticket.status.toUpperCase()}`);

const openTicket = ticket => {
  router.push({
    name: 'inbox_conversation',
    params: {
      accountId: props.accountId,
      conversation_id: ticket.conversationId,
    },
  });
};
</script>

<template>
  <div class="flex flex-col gap-4">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <TabBar
        :tabs="statusTabs"
        :initial-active-tab="activeStatus"
        @tab-changed="tab => (status = tab.key)"
      />
      <div v-if="branchOptions.length > 1" class="w-56">
        <ComboBox
          v-model="branch"
          :options="branchOptions"
          :placeholder="t('JARAS.TICKETS.ALL_BRANCHES')"
        />
      </div>
    </div>

    <div class="overflow-x-auto">
    <BaseTable
      :headers="headers"
      :items="result.tickets"
      :loading="isLoading"
      :no-data-message="t('JARAS.TICKETS.EMPTY')"
    >
      <template #row="{ items }">
        <BaseTableRow
          v-for="ticket in items"
          :key="ticket.conversationId"
          :item="ticket"
          class="cursor-pointer hover:bg-n-alpha-1"
          @click="openTicket(ticket)"
        >
          <template #default>
            <BaseTableCell class="whitespace-nowrap">
              <span class="text-body-main text-n-slate-12 tabular-nums" dir="ltr">
                {{ ticket.no }}
              </span>
            </BaseTableCell>
            <BaseTableCell class="w-full">
              <div class="flex flex-col min-w-48 gap-0.5">
                <span class="text-body-main text-n-slate-12 line-clamp-1">
                  {{ ticket.subject }}
                </span>
                <span
                  v-if="categoryName(ticket.category)"
                  class="text-sm text-n-slate-10 line-clamp-1"
                >
                  {{ categoryName(ticket.category) }}
                </span>
              </div>
            </BaseTableCell>
            <BaseTableCell class="whitespace-nowrap">
              {{ ticket.branch.name || t('JARAS.GENERAL') }}
            </BaseTableCell>
            <BaseTableCell class="whitespace-nowrap">
              <Label
                :label="priorityName(ticket.priority)"
                :color="PRIORITY_COLOR[ticket.priority] || 'slate'"
                compact
              />
            </BaseTableCell>
            <BaseTableCell class="whitespace-nowrap">
              {{ ticket.requester.name }}
            </BaseTableCell>
            <BaseTableCell class="whitespace-nowrap">
              <div class="flex flex-col gap-0.5">
                <span
                  :class="
                    ticket.status === 'late' || ticket.closedLate
                      ? 'text-n-ruby-11'
                      : 'text-n-slate-12'
                  "
                >
                  {{ deadlineText(ticket) }}
                </span>
                <span class="text-sm text-n-slate-10">
                  {{ timeLabel(ticket.dueAt, lang) }}
                </span>
              </div>
            </BaseTableCell>
            <BaseTableCell class="whitespace-nowrap">
              <div class="flex items-center gap-1.5">
                <Label
                  :label="statusText(ticket)"
                  :color="STATUS_COLOR[ticket.status]"
                  compact
                />
                <Label
                  v-if="ticket.escalated && ticket.status !== 'closed'"
                  :label="t('JARAS.TICKETS.STATE.ESCALATED')"
                  color="amber"
                  compact
                />
              </div>
            </BaseTableCell>
          </template>
        </BaseTableRow>
      </template>
    </BaseTable>
    </div>

    <PaginationFooter
      v-if="result.count > result.perPage"
      :current-page="page"
      :total-items="result.count"
      :items-per-page="result.perPage"
      class="relative !px-0"
      @update:current-page="value => (page = value)"
    />
  </div>
</template>
