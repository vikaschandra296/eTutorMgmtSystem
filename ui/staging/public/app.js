const workspace = document.querySelector('#workspace');
const account = document.querySelector('#account');
const title = document.querySelector('#title');
const notice = document.querySelector('#notice');
const admissions = '/v1/admissions/applications';
const cash = '/v1/finance/offline-collections';
const queue = cash + '/allocation-requests';

function element(tag, text, attributes = {}) {
  const node = document.createElement(tag);
  if (text) node.textContent = text;
  for (const [name, value] of Object.entries(attributes)) node.setAttribute(name, value);
  return node;
}

async function request(path, data, key) {
  const options = data === undefined ? {} : {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', ...(key && { 'Idempotency-Key': key }) },
    body: JSON.stringify(data)
  };
  const response = await fetch(path, options);
  const result = await response.json();
  if (!response.ok) throw new Error(result.detail ?? 'Request failed (' + response.status + ').');
  return result;
}

function card(heading) {
  const section = element('section', '', { class: 'card' });
  section.append(element('h2', heading));
  workspace.append(section);
  return section;
}

async function busy(button, action) {
  button.disabled = true;
  notice.textContent = '';
  try {
    await action();
  } catch (error) {
    notice.textContent = error.message;
  } finally {
    button.disabled = false;
  }
}

function button(label, action) {
  const control = element('button', label, { type: 'button' });
  control.addEventListener('click', () => busy(control, action));
  return control;
}

const uuid = '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}';
const branch = ['branchId', 'Branch ID', { pattern: uuid }];
const payment = ['paymentId', 'Payment ID', { pattern: uuid }];
const amount = ['amount', 'Amount (INR)', { inputmode: 'decimal', pattern: '[0-9]{1,15}(\\.[0-9]{1,4})?' }];
const date = ['effectiveOn', 'Effective date', { type: 'date' }];
const labels = {
  id: 'Application ID', applicationNo: 'Application number', version: 'Revision', status: 'Status',
  enrollmentId: 'Enrollment ID', studentId: 'Student ID', feeAccountId: 'Fee account ID',
  demandCount: 'Fee demands created', expiresAt: 'Seat hold expires', paymentId: 'Payment ID',
  amount: 'Amount', currency: 'Currency', receiptNumber: 'Receipt number', receiptId: 'Receipt ID',
  journalId: 'Journal ID', requestId: 'Allocation request ID', demandId: 'Fee demand ID',
  effectiveOn: 'Effective date'
};

function show(output, result) {
  output.replaceChildren();
  for (const [key, label] of Object.entries(labels)) {
    if (result[key] == null) continue;
    const row = element('p');
    row.append(element('strong', label), document.createTextNode(String(result[key])));
    output.append(row);
  }
}

function form(parent, fields, actionLabel, submit) {
  const node = element('form');
  for (const [name, label, options] of fields) {
    const field = element('label', label);
    field.append(element('input', '', { name, required: '', ...options }));
    node.append(field);
  }
  const control = element('button', actionLabel);
  const output = element('div', '', { class: 'result', role: 'status' });
  let lastBody;
  let key;
  node.append(control, output);
  node.addEventListener('submit', event => {
    event.preventDefault();
    void busy(control, async () => {
      const data = Object.fromEntries([...new FormData(node)].map(([name, value]) => [name, value.trim()]));
      const body = JSON.stringify(data);
      if (body !== lastBody) key = crypto.randomUUID();
      lastBody = body;
      await submit(data, key, output);
    });
  });
  parent.append(node);
  return node;
}

function owner() {
  const application = card('New application');
  const enrollment = card('Application progress');
  enrollment.append(element('p', 'Create an application to start.'));
  const saved = sessionStorage.getItem('etutor-admission-progress');
  if (saved) {
    const { branchId, application, index } = JSON.parse(saved);
    admissionProgress(enrollment, branchId, application, index);
  }
  form(application, [branch, ['groupId', 'Learning group ID', { pattern: uuid }],
    ['applicationNo', 'Application number', { maxlength: 64 }],
    ['applicantName', 'Applicant name', { maxlength: 200 }]], 'Save draft', async (data, key, output) => {
    const created = await request(admissions, data, key);
    show(output, created);
    admissionProgress(enrollment, data.branchId, created);
  });
}

function admissionProgress(section, branchId, created, startIndex = 0) {
  const path = admissions + '/' + created.id;
  let version = created.version;
  const steps = [
    ['submission', 'Submit application', []],
    ['review', 'Start review', []],
    ['approval', 'Approve application', []],
    ['seat-reservation', 'Reserve seat', []],
    ['enrollment', 'Enroll student', [
      ['studentNo', 'Student number', { maxlength: 64 }], ['startsOn', 'Enrollment start date', { type: 'date' }]
    ]],
    ['fee-initialization', 'Initialize fees', [['feeStructureId', 'Fee structure ID', { pattern: uuid }]]]
  ];
  section.replaceChildren(element('h2', 'Application progress'));
  const current = element('div', '', { class: 'result', role: 'status' });
  let latest = created;
  show(current, latest);
  const actions = element('div');
  section.append(current, actions);
  function next(index) {
    sessionStorage.setItem('etutor-admission-progress', JSON.stringify({ branchId, application: latest, index }));
    actions.replaceChildren();
    const step = steps[index];
    if (!step) return;
    const [suffix, label, fields] = step;
    form(actions, fields, label, async (data, key) => {
      const result = await request(path + '/' + suffix, { branchId, expectedVersion: version, ...data }, key);
      version = result.version ?? version;
      latest = { id: created.id, applicationNo: created.applicationNo, ...result, version };
      show(current, latest);
      next(index + 1);
    });
  }
  next(startIndex);
}

function cashier() {
  form(card('Record cash collection'), [branch, ['feeAccountId', 'Fee account ID', { pattern: uuid }],
    ['cashReference', 'Cash reference', { maxlength: 64, pattern: '[A-Za-z0-9][A-Za-z0-9._/\\-]{0,63}' }],
    amount], 'Record collection', async (data, key, output) => show(output, await request(cash, data, key)));
  form(card('Request allocation'), [branch, payment, ['demandId', 'Fee demand ID', { pattern: uuid }],
    amount, date], 'Request allocation', async ({ paymentId, ...data }, key, output) =>
    show(output, await request(cash + '/' + paymentId + '/allocation-requests', data, key)));
}

function approver() {
  form(card('Approve cash collection'), [branch, payment, date], 'Approve collection',
    async ({ paymentId, ...data }, key, output) => show(output, await request(cash + '/' + paymentId + '/approval', data, key)));
  const section = card('Allocation approval queue');
  form(section, [branch], 'Load pending requests', async ({ branchId }, _, output) => {
    const history = element('div', '', { role: 'status' });
    const pending = element('div');
    output.replaceChildren(history, pending);
    async function load(cursor) {
      const query = new URLSearchParams({ branchId });
      if (cursor) {
        query.set('afterRequestedAt', cursor.requestedAt);
        query.set('afterRequestId', cursor.requestId);
      }
      const page = await request(queue + '?' + query);
      pending.replaceChildren();
      if (!page.items.length) pending.append(element('p', 'No pending allocation requests.'));
      for (const item of page.items) {
        const row = element('div', '', { class: 'queue-item' });
        show(row, item);
        const key = crypto.randomUUID();
        row.append(button('Approve allocation', async () => {
          const result = await request(queue + '/' + item.requestId + '/approval', { branchId }, key);
          show(history, result);
          row.remove();
          await load();
        }));
        pending.append(row);
      }
      if (page.nextCursor) pending.append(button('Next page', () => load(page.nextCursor)));
    }
    await load();
  });
}

function render(user) {
  account.replaceChildren();
  workspace.replaceChildren();
  if (user) {
    title.textContent = user.role;
    account.append(element('span', user.name), button('Sign out', async () => {
      await request('/sign-out', {});
      sessionStorage.removeItem('etutor-admission-progress');
      render(null);
    }));
    ({ 'staging-owner': owner, 'staging-cashier': cashier, 'staging-approver': approver })[user.name]();
    return;
  }
  title.textContent = 'School operations';
  const login = card('Sign in');
  const instructions = element('div');
  login.append(element('p', 'Use your admissions administrator, cashier, or approver staging account.'),
    button('Start Keycloak sign-in', async () => {
      const device = await request('/device/start', {});
      instructions.replaceChildren(
        element('p', 'Open the link in a private browser window for the account you want to test.'),
        element('a', 'Open Keycloak', { href: device.verification, target: '_blank', rel: 'noreferrer', class: 'action' }),
        element('p', 'Device code: ' + device.code),
        button('Finish sign-in', async () => render((await request('/device/finish', {})).user))
      );
    }), instructions);
}

try {
  render((await request('/session')).user);
} catch (error) {
  notice.textContent = error.message;
}
