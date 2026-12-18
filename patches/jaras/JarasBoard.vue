<script setup>
// The Jaras board: how many tickets are open, late and closed, and where they come from.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';

import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import BaseTable from 'dashboard/components-next/table/BaseTable.vue';
import BaseTableRow from 'dashboard/components-next/table/BaseTableRow.vue';
import BaseTableCell from 'dashboard/components-next/table/BaseTableCell.vue';

import JarasAPI from './api';
import { hoursLabel, dayLabel, daysLabel } from './format';

const props = defineProps({
  accountId: { type: Number, required: true },
  lang: { type: String, default: 'ar' },
});

const { t } = useI18n();

const PERIODS = [7, 30, 90];
const days = ref(30);
const report = ref(null);
const isLoading = ref(true);

const periodTabs = computed(() =>
  PERIODS.map(n => ({
    label: t('JARAS.BOARD.LAST_DAYS', { time: daysLabel(n, props.lang) }),
    days: n,
  }))
);
const activePeriod = computed(() => PERIODS.indexOf(days.value));

const load = async () => {
  isLoading.value = true;
  try {
    report.value = await JarasAPI.report(props.accountId, days.value);
  } catch (error) {
    useAlert(t('JARAS.ERROR'));
  } finally {
    isLoading.value = false;
  }
};
watch([() => props.accountId, days], load, { immediate: true });

const dash = '—';
const totals = computed(() => report.value?.totals ?? {});
const nowCards = computed(() => [
  {
    key: 'open',
    label: t('JARAS.BOARD.OPEN_NOW'),
    value: totals.value.openNow ?? dash,
    tone: 'text-n-slate-12',
  },
  {
    key: 'late',
    label: t('JARAS.BOARD.LATE_NOW'),
    value: totals.value.lateNow ?? dash,
    tone: totals.value.lateNow ? 'text-n-ruby-11' : 'text-n-slate-12',
  },
  {
    key: 'escalated',
    label: t('JARAS.BOARD.ESCALATED_NOW'),
    value: totals.value.escalatedNow ?? dash,
    tone: totals.value.escalatedNow ? 'text-n-amber-11' : 'text-n-slate-12',
  },
]);
const periodCards = computed(() => [
  {
    key: 'opened',
    label: t('JARAS.BOARD.OPENED'),
    value: totals.value.opened ?? dash,
  },
  {
    key: 'closed',
    label: t('JARAS.BOARD.CLOSED'),
    value: totals.value.closed ?? dash,
  },
  {
    key: 'ontime',
    label: t('JARAS.BOARD.ON_TIME'),
    value:
      totals.value.onTimeRate == null ? dash : `${totals.value.onTimeRate}%`,
  },
  {
    key: 'avg',
    label: t('JARAS.BOARD.AVG_CLOSE'),
    value:
      totals.value.avgCloseHours == null
        ? dash
        : hoursLabel(totals.value.avgCloseHours, props.lang),
  },
]);

// Daily bars: opened and closed per day, drawn with the dashboard's own colours.
const dayBars = computed(() => {
  const list = report.value?.byDay ?? [];
  const max = Math.max(1, ...list.map(d => Math.max(d.opened, d.closed)));
  const step = Math.ceil(list.length / 10);
  return list.map((d, index) => ({
    ...d,
    openedHeight: `${(d.opened / max) * 100}%`,
    closedHeight: `${(d.closed / max) * 100}%`,
    label: index % step === 0 ? dayLabel(d.day, props.lang) : '',
    title: `${dayLabel(d.day, props.lang)}: ${t('JARAS.BOARD.OPENED')} ${d.opened}, ${t('JARAS.BOARD.CLOSED')} ${d.closed}`,
  }));
});
const hasDays = computed(() =>
  (report.value?.byDay ?? []).some(d => d.opened || d.closed)
);

const nameOf = row => row[props.lang] || row.name || t('JARAS.GENERAL');
const groupHeaders = first => [
  first,
  t('JARAS.BOARD.OPENED'),
  t('JARAS.BOARD.CLOSED'),
  t('JARAS.BOARD.OPEN_NOW'),
  t('JARAS.BOARD.LATE_NOW'),
  t('JARAS.BOARD.AVG_CLOSE'),
];
const groups = computed(() => [
  {
    key: 'branch',
    title: t('JARAS.BOARD.BY_BRANCH'),
    headers: groupHeaders(t('JARAS.BRANCH')),
    rows: report.value?.byBranch ?? [],
  },
  {
    key: 'category',
    title: t('JARAS.BOARD.BY_CATEGORY'),
    headers: groupHeaders(t('JARAS.CATEGORY')),
    rows: report.value?.byCategory ?? [],
  },
  {
    key: 'priority',
    title: t('JARAS.BOARD.BY_PRIORITY'),
    headers: groupHeaders(t('JARAS.PRIORITY')),
    rows: report.value?.byPriority ?? [],
  },
  {
    key: 'requester',
    title: t('JARAS.BOARD.BY_REQUESTER'),
    headers: groupHeaders(t('JARAS.OPENED_BY')),
    rows: report.value?.byRequester ?? [],
  },
]);
</script>

<template>
  <div class="flex flex-col gap-6">
    <div
      class="flex sm:flex-row flex-col w-full gap-4 sm:gap-14 shadow outline-1 outline outline-n-container rounded-xl bg-n-solid-2 px-6 py-5"
    >
      <template v-for="(card, index) in nowCards" :key="card.key">
        <div v-if="index" class="w-full sm:w-px bg-n-strong" />
        <div class="flex flex-col gap-2 items-start justify-center min-w-[8rem]">
          <span class="text-sm font-medium text-n-slate-11">
            {{ card.label }}
          </span>
          <div
            v-if="isLoading && !report"
            class="w-12 h-6 mb-0.5 rounded-md bg-n-slate-3 animate-pulse"
          />
          <span v-else class="text-2xl font-medium" :class="card.tone">
            {{ card.value }}
          </span>
        </div>
      </template>
    </div>

    <div class="flex flex-wrap items-center justify-between gap-3">
      <span class="text-heading-2 text-n-slate-12">
        {{ t('JARAS.BOARD.PERIOD') }}
      </span>
      <TabBar
        :tabs="periodTabs"
        :initial-active-tab="activePeriod"
        @tab-changed="tab => (days = tab.days)"
      />
    </div>

    <div
      class="flex sm:flex-row flex-col w-full gap-4 sm:gap-14 shadow outline-1 outline outline-n-container rounded-xl bg-n-solid-2 px-6 py-5"
    >
      <template v-for="(card, index) in periodCards" :key="card.key">
        <div v-if="index" class="w-full sm:w-px bg-n-strong" />
        <div class="flex flex-col gap-2 items-start justify-center min-w-[8rem]">
          <span class="text-sm font-medium text-n-slate-11">
            {{ card.label }}
          </span>
          <div
            v-if="isLoading && !report"
            class="w-12 h-6 mb-0.5 rounded-md bg-n-slate-3 animate-pulse"
          />
          <span v-else class="text-2xl font-medium text-n-slate-12">
            {{ card.value }}
          </span>
        </div>
      </template>
    </div>

    <div
      class="flex flex-col gap-4 shadow outline-1 outline outline-n-container rounded-xl bg-n-solid-2 px-6 py-5"
    >
      <div class="flex flex-wrap items-center justify-between gap-3">
        <span class="text-heading-3 text-n-slate-12">
          {{ t('JARAS.BOARD.PER_DAY') }}
        </span>
        <div class="flex items-center gap-4 text-sm text-n-slate-11">
          <span class="inline-flex items-center gap-1.5">
            <span class="rounded-sm size-2.5 bg-n-blue-9" />
            {{ t('JARAS.BOARD.OPENED') }}
          </span>
          <span class="inline-flex items-center gap-1.5">
            <span class="rounded-sm size-2.5 bg-n-teal-9" />
            {{ t('JARAS.BOARD.CLOSED') }}
          </span>
        </div>
      </div>
      <div
        v-if="isLoading && !report"
        class="flex items-center justify-center h-44 text-n-slate-11"
      >
        <Spinner />
      </div>
      <div
        v-else-if="!hasDays"
        class="flex items-center justify-center h-44 text-body-main text-n-slate-10"
      >
        {{ t('JARAS.BOARD.NO_DATA') }}
      </div>
      <div v-else class="flex flex-col gap-2">
        <div class="flex items-end h-40 gap-px border-b border-n-weak">
          <div
            v-for="bar in dayBars"
            :key="bar.day"
            :title="bar.title"
            class="flex items-end justify-center flex-1 h-full min-w-0 gap-px"
          >
            <span
              class="w-1/2 max-w-3 rounded-t-sm bg-n-blue-9"
              :style="{ height: bar.openedHeight }"
            />
            <span
              class="w-1/2 max-w-3 rounded-t-sm bg-n-teal-9"
              :style="{ height: bar.closedHeight }"
            />
          </div>
        </div>
        <div class="flex gap-px">
          <span
            v-for="bar in dayBars"
            :key="bar.day"
            class="flex-1 min-w-0 overflow-visible text-xs text-center whitespace-nowrap text-n-slate-10"
          >
            {{ bar.label }}
          </span>
        </div>
      </div>
    </div>

    <div
      v-for="group in groups"
      :key="group.key"
      class="flex flex-col gap-2"
    >
      <span class="text-heading-3 text-n-slate-12">{{ group.title }}</span>
      <div class="overflow-x-auto">
      <BaseTable
        :headers="group.headers"
        :items="group.rows"
        :loading="isLoading"
        :no-data-message="t('JARAS.BOARD.NO_DATA')"
      >
        <template
          v-for="(header, index) in group.headers"
          :key="index"
          #[`header-${index}`]
        >
          <span class="whitespace-nowrap">{{ header }}</span>
        </template>
        <template #row="{ items }">
          <BaseTableRow v-for="row in items" :key="row.key" :item="row">
            <template #default>
              <BaseTableCell class="min-w-40">
                <span class="text-body-main text-n-slate-12">
                  {{ nameOf(row) }}
                </span>
              </BaseTableCell>
              <BaseTableCell class="w-32 whitespace-nowrap tabular-nums">
                {{ row.opened }}
              </BaseTableCell>
              <BaseTableCell class="w-32 whitespace-nowrap tabular-nums">
                {{ row.closed }}
              </BaseTableCell>
              <BaseTableCell class="w-32 whitespace-nowrap tabular-nums">
                {{ row.openNow }}
              </BaseTableCell>
              <BaseTableCell class="w-32 whitespace-nowrap tabular-nums">
                <span :class="row.lateNow ? 'text-n-ruby-11' : ''">
                  {{ row.lateNow }}
                </span>
              </BaseTableCell>
              <BaseTableCell class="w-40 whitespace-nowrap">
                {{
                  row.avgCloseHours == null
                    ? dash
                    : hoursLabel(row.avgCloseHours, lang)
                }}
              </BaseTableCell>
            </template>
          </BaseTableRow>
        </template>
      </BaseTable>
      </div>
    </div>
  </div>
</template>
