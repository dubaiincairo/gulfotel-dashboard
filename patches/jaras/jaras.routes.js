import { frontendURL } from 'dashboard/helper/URLHelper';
import JarasPage from './JarasPage.vue';

const meta = {
  permissions: ['administrator', 'agent', 'custom_role'],
};

export const routes = [
  {
    path: frontendURL('accounts/:accountId/jaras'),
    name: 'jaras_index',
    meta,
    redirect: to => ({ name: 'jaras_board', params: to.params }),
  },
  {
    path: frontendURL('accounts/:accountId/jaras/board'),
    name: 'jaras_board',
    meta,
    component: JarasPage,
    props: { tab: 'board' },
  },
  {
    path: frontendURL('accounts/:accountId/jaras/tickets'),
    name: 'jaras_tickets',
    meta,
    component: JarasPage,
    props: { tab: 'tickets' },
  },
  {
    path: frontendURL('accounts/:accountId/jaras/settings'),
    name: 'jaras_settings',
    meta: { permissions: ['administrator'] },
    component: JarasPage,
    props: { tab: 'settings' },
  },
];
