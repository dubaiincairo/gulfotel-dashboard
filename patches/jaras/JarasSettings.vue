<script setup>
// Jaras settings for the account (administrators only): who is responsible, who follows every ticket,
// the deadline of each priority, the form (photo, departments), the morning summary and the manager's e-mail copy.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';

import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import ComboBox from 'dashboard/components-next/combobox/ComboBox.vue';
import TagMultiSelectComboBox from 'dashboard/components-next/combobox/TagMultiSelectComboBox.vue';
import TagInput from 'dashboard/components-next/taginput/TagInput.vue';

import JarasAPI from './api';

const props = defineProps({
  accountId: { type: Number, required: true },
  lang: { type: String, default: 'ar' },
});

const { t } = useI18n();

const PRIORITIES = ['urgent', 'high', 'normal'];
const isLoading = ref(true);
const isSaving = ref(false);
const failed = ref(false);
const agents = ref([]);
const saved = ref('');
const form = ref({
  responsibleId: '',
  followerIds: [],
  hours: { urgent: 1, high: 4, normal: 24 },
  requirePhoto: true,
  departments: [],
  morningSummary: true,
  managerEmail: '',
});

const snapshot = () => JSON.stringify(form.value);
const fill = settings => {
  form.value = {
    responsibleId: settings.responsibleId ?? '',
    followerIds: [...(settings.followerIds ?? [])],
    hours: { ...settings.hours },
    requirePhoto: !!settings.requirePhoto,
    departments: [...(settings.departments ?? [])],
    morningSummary: settings.morningSummary !== false,
    managerEmail: settings.managerEmail ?? '',
  };
  saved.value = snapshot();
};

const load = async () => {
  isLoading.value = true;
  failed.value = false;
  try {
    const data = await JarasAPI.settings(props.accountId);
    agents.value = data.agents ?? [];
    fill(data.settings);
  } catch (error) {
    failed.value = true;
    useAlert(t('JARAS.ERROR'));
  } finally {
    isLoading.value = false;
  }
};
watch(() => props.accountId, load, { immediate: true });

const agentOptions = computed(() =>
  agents.value.map(agent => ({ value: agent.id, label: agent.name }))
);

const hourError = key => {
  const value = form.value.hours[key];
  return Number.isInteger(value) && value >= 1 && value <= 720
    ? ''
    : t('JARAS.SETTINGS.HOURS_ERROR');
};
const departmentList = computed(() => [
  ...new Set(form.value.departments.map(name => String(name).trim())),
]);
const departmentsError = computed(() =>
  departmentList.value.length <= 20 &&
  departmentList.value.every(name => name.length >= 2 && name.length <= 40)
    ? ''
    : t('JARAS.SETTINGS.FORM.DEPARTMENTS_ERROR')
);
const emailError = computed(() => {
  const email = form.value.managerEmail.trim();
  return !email || /^[^\s@,;<>]+@[^\s@,;<>]+\.[^\s@,;<>]+$/.test(email)
    ? ''
    : t('JARAS.SETTINGS.ALERTS.EMAIL_ERROR');
});
const isValid = computed(
  () =>
    PRIORITIES.every(key => !hourError(key)) &&
    !departmentsError.value &&
    !emailError.value
);
const isDirty = computed(() => snapshot() !== saved.value);

const save = async () => {
  if (!isValid.value || isSaving.value) return;
  isSaving.value = true;
  try {
    const data = await JarasAPI.saveSettings(props.accountId, {
      responsibleId: form.value.responsibleId || null,
      followerIds: form.value.followerIds,
      hours: form.value.hours,
      requirePhoto: form.value.requirePhoto,
      departments: departmentList.value,
      morningSummary: form.value.morningSummary,
      managerEmail: form.value.managerEmail.trim(),
    });
    fill(data.settings);
    useAlert(t('JARAS.SETTINGS.SAVED'));
  } catch (error) {
    useAlert(t('JARAS.SETTINGS.SAVE_FAILED'));
  } finally {
    isSaving.value = false;
  }
};
</script>

<template>
  <div
    v-if="isLoading"
    class="flex items-center justify-center py-20 text-n-slate-11"
  >
    <Spinner />
  </div>
  <div v-else-if="failed" class="flex flex-col items-center gap-3 py-20">
    <span class="text-body-main text-n-slate-11">{{ t('JARAS.ERROR') }}</span>
    <Button :label="t('JARAS.RETRY')" size="sm" slate faded @click="load" />
  </div>
  <form v-else class="flex flex-col max-w-2xl gap-8" @submit.prevent="save">
    <section class="flex flex-col gap-4">
      <div class="flex flex-col gap-1">
        <span class="text-heading-2 text-n-slate-12">
          {{ t('JARAS.SETTINGS.PEOPLE.TITLE') }}
        </span>
        <p class="mb-0 text-body-main text-n-slate-11">
          {{ t('JARAS.SETTINGS.PEOPLE.TEXT') }}
        </p>
      </div>
      <div class="flex flex-col gap-1">
        <label class="mb-0.5 text-heading-3 text-n-slate-12">
          {{ t('JARAS.SETTINGS.RESPONSIBLE.LABEL') }}
        </label>
        <ComboBox
          v-model="form.responsibleId"
          :options="agentOptions"
          :placeholder="t('JARAS.SETTINGS.RESPONSIBLE.NONE')"
          :message="t('JARAS.SETTINGS.RESPONSIBLE.HELP')"
        />
      </div>
      <div class="flex flex-col gap-1">
        <label class="mb-0.5 text-heading-3 text-n-slate-12">
          {{ t('JARAS.SETTINGS.FOLLOWERS.LABEL') }}
        </label>
        <TagMultiSelectComboBox
          v-model="form.followerIds"
          :options="agentOptions"
          :placeholder="t('JARAS.SETTINGS.FOLLOWERS.NONE')"
          :message="t('JARAS.SETTINGS.FOLLOWERS.HELP')"
        />
      </div>
    </section>

    <section class="flex flex-col gap-4">
      <div class="flex flex-col gap-1">
        <span class="text-heading-2 text-n-slate-12">
          {{ t('JARAS.SETTINGS.DEADLINES.TITLE') }}
        </span>
        <p class="mb-0 text-body-main text-n-slate-11">
          {{ t('JARAS.SETTINGS.DEADLINES.TEXT') }}
        </p>
      </div>
      <div class="grid gap-4 sm:grid-cols-3">
        <Input
          v-for="key in PRIORITIES"
          :key="key"
          v-model="form.hours[key]"
          type="number"
          min="1"
          max="720"
          :label="t(`JARAS.SETTINGS.DEADLINES.${key.toUpperCase()}`)"
          :message="hourError(key)"
          :message-type="hourError(key) ? 'error' : 'info'"
        />
      </div>
    </section>

    <section class="flex flex-col gap-4">
      <span class="text-heading-2 text-n-slate-12">
        {{ t('JARAS.SETTINGS.FORM.TITLE') }}
      </span>
      <div
        class="flex items-center justify-between gap-4 px-4 py-3 outline outline-1 outline-n-weak rounded-xl"
      >
        <div class="flex flex-col gap-1">
          <span class="text-heading-3 text-n-slate-12">
            {{ t('JARAS.SETTINGS.FORM.PHOTO') }}
          </span>
          <span class="text-body-main text-n-slate-11">
            {{ t('JARAS.SETTINGS.FORM.PHOTO_HELP') }}
          </span>
        </div>
        <Switch v-model="form.requirePhoto" />
      </div>
      <div class="flex flex-col gap-1">
        <span class="text-heading-3 text-n-slate-12">
          {{ t('JARAS.SETTINGS.FORM.DEPARTMENTS') }}
        </span>
        <div
          class="px-3 py-2 outline outline-1 outline-n-weak rounded-lg bg-n-alpha-black2"
        >
          <TagInput
            v-model="form.departments"
            allow-create
            :placeholder="t('JARAS.SETTINGS.FORM.DEPARTMENTS_PLACEHOLDER')"
          />
        </div>
        <span
          class="text-xs"
          :class="departmentsError ? 'text-n-ruby-11' : 'text-n-slate-11'"
        >
          {{ departmentsError || t('JARAS.SETTINGS.FORM.DEPARTMENTS_HELP') }}
        </span>
      </div>
    </section>

    <section class="flex flex-col gap-4">
      <span class="text-heading-2 text-n-slate-12">
        {{ t('JARAS.SETTINGS.ALERTS.TITLE') }}
      </span>
      <div
        class="flex items-center justify-between gap-4 px-4 py-3 outline outline-1 outline-n-weak rounded-xl"
      >
        <div class="flex flex-col gap-1">
          <span class="text-heading-3 text-n-slate-12">
            {{ t('JARAS.SETTINGS.ALERTS.SUMMARY') }}
          </span>
          <span class="text-body-main text-n-slate-11">
            {{ t('JARAS.SETTINGS.ALERTS.SUMMARY_HELP') }}
          </span>
        </div>
        <Switch v-model="form.morningSummary" />
      </div>
      <Input
        v-model="form.managerEmail"
        type="email"
        :label="t('JARAS.SETTINGS.ALERTS.EMAIL')"
        :placeholder="t('JARAS.SETTINGS.ALERTS.EMAIL_PLACEHOLDER')"
        :message="emailError || t('JARAS.SETTINGS.ALERTS.EMAIL_HELP')"
        :message-type="emailError ? 'error' : 'info'"
      />
    </section>

    <div>
      <Button
        type="submit"
        :label="t('JARAS.SETTINGS.SAVE')"
        :is-loading="isSaving"
        :disabled="!isDirty || !isValid || isSaving"
      />
    </div>
  </form>
</template>
