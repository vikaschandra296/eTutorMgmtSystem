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
  if (response.status === 401 && path.startsWith('/v1/')) render(null);
  if (!response.ok) throw Object.assign(new Error(result.detail ?? 'Request failed (' + response.status + ').'),
    { status: response.status });
  return result;
}

function card(heading) {
  const section = element('section', '', { class: 'card' });
  section.append(element('h2', heading));
  workspace.append(section);
  return section;
}

async function busy(button, action) {
  const original = button.textContent;
  button.textContent = 'Working…';
  button.disabled = true;
  notice.textContent = '';
  try {
    await action();
  } catch (error) {
    notice.textContent = error.message;
    notice.scrollIntoView({ block: 'nearest' });
  } finally {
    button.textContent = original;
    button.disabled = false;
  }
}

function button(label, action) {
  const control = element('button', label, { type: 'button' });
  control.addEventListener('click', () => busy(control, action));
  return control;
}

const uuid = '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}';
const branch = ['branchId', 'Branch', { choices: [] }];
const payment = ['paymentId', 'Payment ID', { pattern: uuid }];
const amount = ['amount', 'Amount (INR)', { inputmode: 'decimal', pattern: '[0-9]{1,15}(\\.[0-9]{1,4})?' }];
const date = ['effectiveOn', 'Effective date', { type: 'date' }];
const labels = {
  studentNo: 'Student number', legalName: 'Legal name', preferredName: 'Preferred name',
  startsOn: 'Enrollment start', groupId: 'Learning group ID', revision: 'Profile revision',
  id: 'Application ID', applicationNo: 'Application number', version: 'Revision', status: 'Status',
  enrollmentId: 'Enrollment ID', studentId: 'Student ID', feeAccountId: 'Fee account ID',
  demandCount: 'Fee demands created', expiresAt: 'Seat hold expires', paymentId: 'Payment ID',
  amount: 'Amount', currency: 'Currency', receiptNumber: 'Receipt number', receiptId: 'Receipt ID',
  journalId: 'Journal ID', requestId: 'Request ID', demandId: 'Fee demand ID',
  absentOn: 'Absent on', approvedAt: 'Approved at',
  reliefTotal: 'Approved fee reductions', category: 'Category', basis: 'Calculation', reason: 'Reason',
  requestedAt: 'Requested', decidedAt: 'Decided', outstanding: 'Outstanding', allocated: 'Applied to fees', dueOn: 'Due date', recordedAt: 'Recorded at',
  effectiveOn: 'Effective date'
};

function show(output, result) {
  output.replaceChildren();
  for (const [key, label] of Object.entries(labels)) {
    if (result[key] == null) continue;
    const row = element('p');
    row.append(element('strong', label), document.createTextNode(key === 'status' ? String(result[key]).replaceAll('_', ' ').toLowerCase() : String(result[key])));
    output.append(row);
  }
}

function form(parent, fields, actionLabel, submit) {
  const node = element('form');
  for (const [name, label, options] of fields) {
    const field = element('label', label);
    const { choices, multiline, ...attributes } = options;
    const input = element(choices ? 'select' : multiline ? 'textarea' : 'input', '', { name, required: '', ...attributes });
    if (choices) {
      input.append(element('option', 'Choose…', { value: '' }));
      for (const [value, title] of choices) input.append(element('option', title, { value }));
    }
    if (options.value !== undefined) input.removeAttribute('required');
    const hint = element('small');
    input.addEventListener('invalid', () => {
      hint.textContent = input.validity.patternMismatch && options.pattern === uuid
        ? 'Paste the complete ID, including all four hyphens.' : input.validationMessage;
    });
    input.addEventListener('input', () => {
      hint.textContent = '';
      input.setCustomValidity(input.value && !input.value.trim() ? 'Enter a value.' : '');
    });
    field.append(input, hint);
    node.append(field);
  }
  const control = element('button', actionLabel);
  const output = element('div', '', { class: 'result', role: 'status' });
  let lastBody;
  let key;
  node.append(control, output);
  node.addEventListener('submit', event => {
    event.preventDefault();
    if (control.disabled) return;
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

function attendance(teacher = false) {
  const section = card('Attendance');
  const view = element('div');
  let assignedBranch;
  const fields = [branch, ['groupId', teacher ? 'Assigned class' : 'Learning group ID', teacher ? { choices: [] } : { pattern: uuid }],
    ['date', 'Register date', { type: 'date' }]];
  let dirty = false;
  let saving = false;
  const filter = form(section, fields, 'Load register', async data => {
    if (saving || (dirty && !confirm('Discard unsaved attendance changes?'))) return;
    if (teacher && data.branchId !== assignedBranch) throw new Error('Load the assigned classes for this branch first.');
    await load(data);
  });
  if (teacher) {
    const group = filter.elements.groupId;
    const branchInput = filter.elements.branchId;
    const clear = () => {
      assignedBranch = undefined;
      group.replaceChildren(element('option', 'Load assigned classes first', { value: '' }));
      view.replaceChildren();
    };
    branchInput.addEventListener('input', clear);
    filter.before(button('Load assigned classes', async () => {
      if (!branchInput.reportValidity()) return;
      const branchId = branchInput.value.trim();
      const workspace = await request('/v1/academic/teacher-workspace', { branchId }, crypto.randomUUID());
      if (branchInput.value.trim() !== branchId) return;
      assignedBranch = branchId;
      group.replaceChildren(element('option', workspace.classes.length ? 'Choose class' : 'No assigned classes', { value: '' }),
        ...workspace.classes.map(item => element('option', item.code + ' · ' + item.year, { value: item.id })));
    }));
    clear();
  }
  section.append(view);
  filter.addEventListener('input', () => {
    if (!dirty && !saving) view.replaceChildren();
  });
  const today = new Date();
  filter.elements.date.value = new Date(today.getTime() - today.getTimezoneOffset() * 60000).toISOString().slice(0, 10);

  async function load(data, message = '') {
    view.replaceChildren();
    dirty = false;
    const rows = await request('/v1/attendance/register', data, crypto.randomUUID());
    const summary = element('p', message, { role: 'status' });
    const daily = element('div');
    const monthly = element('div');
    const studentLabel = row => row.name + ' · ' + row.studentNo;
    view.append(summary, element('h3', 'Daily register · ' + data.date),
      element('p', 'Branch ' + data.branchId + ' · Group ' + data.groupId), daily, monthly);
    const entries = [];
    const stats = element('p', '', { role: 'status' });
    const list = element('div');
    const changes = () => entries.filter(({ row, select }) => select.value !== (row.mark || ''));
    const update = () => {
      dirty = changes().length > 0;
      save.disabled = !dirty;
      const count = mark => entries.filter(entry => entry.select.value === mark).length;
      stats.textContent = entries.length + ' students · ' + count('ABSENT') + ' absent · ' +
        count('') + ' unmarked · ' + changes().length + ' unsaved';
    };
    for (const row of rows) {
      if (!row.eligible && !row.mark) continue;
      const label = element('label', studentLabel(row), { class: 'attendance-row' });
      const select = element('select');
      for (const mark of ['', 'Present', 'Absent', 'Late', 'Excused']) {
        if (mark || !row.mark) select.append(element('option', mark || 'Unmarked', { value: mark.toUpperCase() }));
      }
      select.value = row.mark || '';
      select.disabled = !row.eligible;
      select.addEventListener('change', update);
      label.append(select);
      list.append(label);
      entries.push({ row, select });
    }
    const fill = button('Mark unmarked present', () => {
      for (const { select } of entries) if (!select.value && !select.disabled) select.value = 'PRESENT';
      update();
    });
    let previous;
    let key;
    const save = button('Save attendance', async () => {
      const marks = changes().map(({ row, select }) => ({
        enrollmentId: row.enrollmentId, revision: row.revision, mark: select.value
      }));
      if (!marks.length) return;
      if (marks.length > 1000) throw new Error('Save up to 1,000 changes at a time.');
      const fingerprint = JSON.stringify(marks);
      if (previous !== fingerprint) key = crypto.randomUUID();
      previous = fingerprint;
      saving = true;
      fill.disabled = true;
      entries.forEach(entry => { entry.select.disabled = true; });
      try {
        const result = await request('/v1/attendance/marks', { ...data, marks }, key);
        await load(data, result.saved + ' attendance records saved.');
      } catch (error) {
        if (error.status === 409) {
          throw new Error('Attendance changed. Reload the register and review the latest marks before saving.');
        }
        throw error;
      } finally {
        saving = false;
        fill.disabled = false;
        entries.forEach(({ row, select }) => { select.disabled = !row.eligible; });
      }
    });
    if (entries.length) daily.append(stats, fill, list, save);
    else daily.append(element('p', 'No active enrollments for this date.'));
    update();

    monthly.append(element('h3', 'Monthly report · ' + data.date.slice(0, 7)),
      element('p', 'Saved marks only. Late counts as attended. Excused and unmarked days are excluded.'));
    const report = element('div');
    function showReport(absencesOnly) {
      report.replaceChildren();
      for (const row of rows) {
        const absent = row.absenceDates.length;
        if (absencesOnly && !absent) continue;
        const attended = row.present + row.late;
        const total = attended + absent;
        const rate = total ? (100 * attended / total).toFixed(1) + '%' : 'No counted days';
        const item = element('div', '', { class: 'queue-item' });
        item.append(element('strong', studentLabel(row) + ' · ' + rate),
          element('p', row.present + ' present · ' + row.late + ' late · ' + absent + ' absent · ' + row.excused + ' excused'));
        if (absent) item.append(element('p', 'Absent on ' + row.absenceDates.join(', ')));
        report.append(item);
      }
      if (!report.children.length) report.append(element('p', absencesOnly ? 'No recorded absences.' : 'No students found.'));
    }
    monthly.append(button('All students', () => showReport(false)),
      button('Students with absences', () => showReport(true)), report);
    showReport(false);
  }
}

function students() {
  const section = card('Student directory');
  const results = element('div');
  const detail = element('div');
  let generation = 0;
  async function openProfile(branchId, studentId) {
    const current = ++generation;
    detail.replaceChildren();
    const profile = await request('/v1/students/profile', { branchId, studentId }, crypto.randomUUID());
    if (current !== generation) return;
    const summary = element('div', '', { class: 'result' });
    show(summary, profile);
    detail.append(element('h3', profile.legalName), summary,
      element('p', 'These details apply to this branch. Clear a field to remove its value.'));
    const editor = form(detail, [
      ['preferredName', 'Preferred name', { maxlength: 100, value: profile.preferredName }],
      ['guardianName', 'Guardian name', { maxlength: 150, value: profile.guardianName }],
      ['guardianPhone', 'Guardian phone', { type: 'tel', pattern: '[+]?[0-9]{7,15}',
        placeholder: '7–15 digits, optional +', maxlength: 16, value: profile.guardianPhone }]
    ], 'Save profile', async (data, key, output) => {
      output.replaceChildren();
      const inputs = [...editor.querySelectorAll('input')];
      inputs.forEach(input => { input.readOnly = true; });
      try {
        const saved = await request('/v1/students/profile/update',
          { branchId, studentId, revision: profile.revision, ...data }, key);
        Object.assign(profile, data, saved);
        show(summary, profile);
        output.textContent = 'Profile saved.';
      } catch (error) {
        if (error.status !== 409) throw error;
        output.append(element('p', 'This profile changed. Copy any unsaved edits before reloading.'),
          button('Reload profile', () => openProfile(branchId, studentId)));
      } finally {
        inputs.forEach(input => { input.readOnly = false; });
      }
    });
    detail.scrollIntoView({ block: 'nearest' });
  }
  async function search(data) {
    const current = ++generation;
    detail.replaceChildren();
    const page = await request('/v1/students/search', data, crypto.randomUUID());
    if (current !== generation) return;
    results.replaceChildren();
    if (!page.items.length) results.append(element('p', 'No students found in this branch.'));
    for (const item of page.items) {
      const row = element('div', '', { class: 'queue-item' });
      row.append(element('p', item.legalName + ' · ' + item.studentNo),
        button('Open profile', () => openProfile(data.branchId, item.studentId)));
      results.append(row);
    }
    if (page.nextStudentId) results.append(button('Next page', () =>
      search({ ...data, afterStudentId: page.nextStudentId })));
  }
  form(section, [branch, ['query', 'Student number or name', { maxlength: 200 }]],
    'Search students', async data => {
      results.replaceChildren();
      await search(data);
    });
  section.append(results, detail);
}

function teachingPlan() {
  const section = card('Teachers and timetable');
  const view = element('div');
  const path = '/v1/academic/timetable';
  const days = ['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'];
  let generation = 0;
  const lookup = form(section, [branch], 'Load branch', data => load(data.branchId));
  section.append(view);
  lookup.addEventListener('input', () => { generation++; view.replaceChildren(); });

  async function load(branchId, message = '') {
    const current = ++generation;
    view.replaceChildren(element('p', message || 'Loading timetable…'));
    const plan = await request(path, { branchId }, crypto.randomUUID());
    if (current !== generation) return;
    view.replaceChildren(element('p', message, { role: 'status' }));
    const teachers = new Map(plan.teachers.map(t => [t.id, t]));
    const groups = new Map(plan.groups.map(g => [g.id, g]));
    const assignments = new Map(plan.assignments.map(a => [a.id, a]));
    const active = plan.teachers.filter(t => t.active);
    const available = plan.assignments.filter(a => teachers.get(a.teacherId).active);
    const teacherName = t => t.name + ' (' + t.code + ')';
    const groupName = g => g.code + ' · ' + g.year;
    const assignmentName = a => a.subject + ' · ' + groupName(groups.get(a.groupId)) + ' · ' + teacherName(teachers.get(a.teacherId));
    const options = (rows, label) => ({ choices: rows.map(row => [row.id, label(row)]) });
    const controls = element('div');
    const editor = element('div');
    const schedule = element('div');
    view.append(controls, editor, schedule);
    let saving = false;
    async function save(action, fields, key) {
      if (saving || current !== generation) return;
      saving = true;
      try {
        await request(path + '/change', { branchId, action, ...fields }, key);
      } catch (error) {
        saving = false;
        if (error.status === 403) throw new Error('Timetable management permission is required.');
        if (error.status !== 409) throw error;
        const messages = {
          CREATE_TEACHER: 'This staff code is already in use.',
          ASSIGN: 'This teacher already has that subject and class.',
          EDIT_TEACHER: 'Reload the profile and remove scheduled periods before deactivating a teacher.',
          UNASSIGN: 'Remove scheduled periods before removing this assignment.',
          REMOVE_PERIOD: 'The period changed. Reload the branch to review it.'
        };
        throw new Error(messages[action] || 'Check for an overlapping teacher, class or room. Reload if another user edited the timetable.');
      }
      if (current === generation) await load(branchId, 'Saved. Refresh the branch if the timetable does not reload.');
    }
    function editTeacher(t) {
      editor.replaceChildren(element('h3', t ? 'Edit ' + teacherName(t) : 'Add teacher'));
      const fields = [['name','Teacher name',{ maxlength:120 }], ['email','Email (optional)',{ type:'email', maxlength:254, value:t?.email || '' }]];
      if (t) fields.push(['active','Status',{ choices:[['true','Active'],['false','Inactive']] }]);
      else fields.unshift(['code','Staff code',{ maxlength:32, pattern:'[A-Za-z0-9][A-Za-z0-9._\\-]*' }]);
      const node = form(editor, fields, 'Save teacher', (data, key) => t
        ? save('EDIT_TEACHER', { ...data, active:data.active === 'true', id:t.id, revision:t.revision }, key)
        : save('CREATE_TEACHER', data, key));
      if (t) {
        node.elements.namedItem('name').value = t.name;
        node.elements.active.value = String(t.active);
      }
    }
    function assign() {
      editor.replaceChildren(element('h3', 'Assign a subject'));
      if (!active.length || !plan.groups.length) {
        editor.append(element('p', 'Add an active teacher and a learning group first.'));
        return;
      }
      form(editor, [['teacherId','Teacher',options(active,teacherName)], ['groupId','Class and year',options(plan.groups,groupName)],
        ['subject','Subject',{ maxlength:100 }]], 'Save assignment', (data, key) => save('ASSIGN', data, key));
    }
    function period(p) {
      editor.replaceChildren(element('h3', p ? 'Move or edit period' : 'Schedule a weekly period'));
      if (!available.length) {
        editor.append(element('p', 'Assign a subject to an active teacher first.'));
        return;
      }
      const node = form(editor, [['assignmentId','Subject, class and teacher',options(available,assignmentName)],
        ['day','Weekday',{ choices:days.map((day,i) => [String(i+1),day]) }],
        ['start','Start time',{ type:'time' }], ['end','End time',{ type:'time' }], ['room','Room',{ maxlength:64 }]],
        'Save period', (data, key) => {
          if (data.start >= data.end) throw new Error('End time must be after start time.');
          return save(p ? 'RESCHEDULE' : 'SCHEDULE', { ...data, day:Number(data.day),
            ...(p && { id:p.id, revision:p.revision }) }, key);
        });
      if (p) for (const field of ['assignmentId','day','start','end','room']) node.elements.namedItem(field).value = p[field];
    }
    controls.append(button('Add teacher', () => editTeacher()), button('Assign subject', assign),
      button('Schedule period', () => period()));
    function remove(label, action, data, description) {
      const key = crypto.randomUUID();
      return button(label, () => {
        if (confirm('Remove ' + description + '?')) return save(action, data, key);
      });
    }
    schedule.append(element('h3', 'Weekly timetable'));
    const filter = element('select', '', { 'aria-label':'Filter by teacher or class' });
    filter.append(element('option','All teachers and classes',{ value:'' }));
    for (const t of active) filter.append(element('option',teacherName(t),{ value:t.id }));
    for (const g of plan.groups) filter.append(element('option',groupName(g),{ value:g.id }));
    const week = element('div');
    schedule.append(filter,week);
    function display() {
      week.replaceChildren();
      let day = 0;
      for (const p of plan.periods) {
        const a = assignments.get(p.assignmentId);
        if (filter.value && ![a.teacherId,a.groupId].includes(filter.value)) continue;
        if (day !== p.day) week.append(element('h3', days[p.day-1]));
        day = p.day;
        const row = element('div','',{ class:'queue-item' });
        const label = days[p.day-1] + ' ' + p.start + ' · ' + assignmentName(a);
        row.append(element('strong', p.start + ' – ' + p.end + ' · ' + p.room), element('p', assignmentName(a)),
          button('Edit period', () => { period(p); editor.scrollIntoView({ block:'nearest' }); }),
          remove('Remove period','REMOVE_PERIOD',{ id:p.id,revision:p.revision },label));
        week.append(row);
      }
      if (!day) week.append(element('p','No weekly periods scheduled for this selection.'));
    }
    filter.addEventListener('change',display);
    display();
    schedule.append(element('h3', 'Teachers · ' + teachers.size));
    for (const t of plan.teachers) {
      const row = element('div','',{ class:'queue-item' });
      row.append(element('strong',teacherName(t) + (t.active ? '' : ' · Inactive')),element('p',t.email),
        button('Edit teacher', () => { editTeacher(t); editor.scrollIntoView({ block:'nearest' }); }));
      schedule.append(row);
    }
    schedule.append(element('h3','Subject assignments · ' + assignments.size));
    for (const a of plan.assignments) {
      const row = element('div','',{ class:'queue-item' });
      row.append(element('p',assignmentName(a)),remove('Remove assignment','UNASSIGN',{ id:a.id },assignmentName(a)));
      schedule.append(row);
    }
  }
}

function examinations(teacher = false) {
  const section = card(teacher ? 'Exam marks' : 'Examinations and results');
  const view = element('div');
  const endpoint = '/v1/academic/exams';
  let generation = 0;
  const filter = form(section, [branch], 'Load exams', data => load(data.branchId));
  filter.addEventListener('input', () => { generation++; view.replaceChildren(); });
  section.append(view);

  async function load(branchId, selected, message = '') {
    const current = ++generation;
    view.replaceChildren(element('p', message || 'Loading exams…'));
    const data = await request(endpoint, { branchId }, crypto.randomUUID());
    if (current !== generation) return;
    view.replaceChildren(element('p', message, { role:'status' }));
    const editor = element('div');
    const detail = element('div');
    let saving = false;
    async function change(action, fields, key, id) {
      if (saving || generation !== current) return;
      saving = true;
      try {
        const result = await request(endpoint + '/change', { branchId, action, ...fields }, key);
        if (generation === current) await load(branchId, id || result.id, 'Saved.');
      } catch (error) {
        if (error.status === 409) {
          throw new Error(action === 'SCHEDULE' ? 'This class or room already has an overlapping exam.' :
            'Check the marks and reload the exam if another staff member made changes.');
        }
        throw error;
      } finally {
        saving = false;
      }
    }
    const examSelect = element('select', '', { 'aria-label':'Select exam' });
    examSelect.append(element('option','Select exam',{value:''}));
    for (const exam of data.exams) examSelect.append(element('option',
      [exam.date, exam.title, exam.subject, exam.class, exam.year].join(' · '), { value:exam.id }));
    examSelect.value = selected || '';
    if (!teacher) view.append(button('Schedule exam', () => {
      editor.replaceChildren();
      if (!data.subjects.length) {
        editor.append(element('p','Assign a subject to a class in Teachers and timetable first.'));
        return;
      }
      form(editor, [['title','Exam title',{ maxlength:100 }],
        ['choice','Class and subject',{ choices:data.subjects.map((entry,i) =>
          [String(i), [entry.class, entry.year, entry.subject].join(' · ')]) }],
        ['date','Exam date',{ type:'date' }], ['start','Start time',{ type:'time' }],
        ['end','End time',{ type:'time' }], ['room','Room',{ maxlength:64 }],
        ['max','Maximum marks',{ inputmode:'decimal', maxlength:9 }],
        ['pass','Pass mark',{ inputmode:'decimal', maxlength:9 }]], 'Save exam', ({ choice,...fields },key) => {
        const { groupId,subject } = data.subjects[Number(choice)];
        return change('SCHEDULE',{ ...fields,groupId,subject },key);
      });
    }),editor);
    view.append(examSelect,detail);

    function reportCard(student) {
      const report = element('div', '', { id:'exam-print' });
      report.append(element('h3','Report card'),element('p',student.name + ' · ' + student.number));
      for (const exam of data.exams.filter(item => item.published).slice().reverse()) {
        const result = exam.results.find(row => row.studentId === student.studentId);
        if (!result) continue;
        report.append(element('p',[exam.date,exam.year,exam.class,exam.title,exam.subject,
          result.absent ? 'Absent' : result.score + ' / ' + exam.max + ' · Grade ' + result.grade].join(' · ')));
      }
      detail.querySelector('#exam-print')?.remove();
      report.append(button('Print report card', () => window.print()));
      detail.append(report);
      report.scrollIntoView({ block:'nearest' });
    }

    function showExam() {
      detail.replaceChildren();
      const exam = data.exams.find(item => item.id === examSelect.value);
      if (!exam) return;
      const fields = { id:exam.id,revision:exam.revision };
      detail.append(element('h3',exam.title + ' · ' + exam.subject),
        element('p', [exam.date,exam.start + '–' + exam.end,exam.room,'Maximum ' + exam.max,
          'Pass ' + exam.pass,exam.published ? 'Published' : 'Draft'].join(' · ')));
      if (exam.published) {
        const present = exam.results.filter(row => !row.absent);
        const passes = present.filter(row => row.grade !== 'Fail').length;
        const average = present.length ? (present.reduce((sum,row) => sum + Number(row.score),0)/present.length).toFixed(2) : '—';
        detail.append(element('p', 'Class average ' + average + ' / ' + exam.max + ' · ' + passes +
          ' passed · ' + (present.length - passes) + ' failed · ' + (exam.results.length - present.length) + ' absent'));
        for (const row of exam.results) {
          const item = element('div','',{class:'queue-item'});
          item.append(element('p',row.name + ' · ' + row.number + ' · ' +
            (row.absent ? 'Absent' : row.score + ' / ' + exam.max + ' · Grade ' + row.grade)),
            ...(!teacher ? [button('Open report card', () => reportCard(row))] : []));
          detail.append(item);
        }
        return;
      }
      const rosterKey = crypto.randomUUID();
    if (!teacher)   detail.append(button('Add eligible students', () => change('ROSTER',fields,rosterKey)));
      const inputs = exam.results.map(row => {
        const line = element('div','',{class:'queue-item'});
        line.append(element('strong',row.name + ' · ' + row.number));
        const score = element('input','',{type:'number',step:'0.01',min:'0',max:exam.max,'aria-label':'Marks for ' + row.number});
        score.value = row.score ?? '';
        const absent = element('input','',{type:'checkbox'});
        absent.checked = row.absent;
        score.disabled = row.absent;
        absent.addEventListener('change',() => { score.disabled = absent.checked; });
        const check = element('label','Absent');
        check.append(absent);
        line.append(score,check);
        detail.append(line);
        return { row,score,absent };
      });
      let previous;
      let marksKey;
      detail.append(button('Save marks', () => {
        const marks = inputs.filter(({row,score,absent}) => absent.checked !== row.absent ||
          (!absent.checked && score.value !== '' && (row.score === null || Number(score.value) !== Number(row.score))))
          .map(({row,score,absent}) => ({ id:row.id, absent:absent.checked,score:absent.checked ? null : score.value }));
        if (!marks.length) return;
        if (marks.length > 500 || marks.some(mark => !mark.absent &&
            (!/^[0-9]{1,6}([.][0-9]{1,2})?$/.test(mark.score) || Number(mark.score)>Number(exam.max)))) {
          throw new Error('Enter marks between zero and the maximum, or mark the student absent. Save up to 500 changes at a time.');
        }
        const fingerprint = JSON.stringify(marks);
        if (fingerprint !== previous) marksKey = crypto.randomUUID();
        previous = fingerprint;
        return change('MARK',{...fields,marks},marksKey);
      }));
      if (!teacher && exam.results.length && exam.results.every(row => row.score !== null || row.absent)) {
        const key = crypto.randomUUID();
        detail.append(button('Publish results', () => {
          if (inputs.some(({row,score,absent}) => row.absent !== absent.checked ||
              (!row.absent && (score.value === '' || Number(score.value) !== Number(row.score))))) {
            throw new Error('Save your edits before publishing results.');
          }
          if (confirm('Publish these results? Marks will be locked.')) return change('PUBLISH',fields,key);
        }));
      }
    }
    examSelect.addEventListener('change',showExam);
    showExam();
  }
}

function academicCalendar() {
  const section = card('Academic calendar');
  const view = element('div');
  const endpoint = '/v1/academic/calendar';
  const labels = { HOLIDAY: 'Holiday', CLOSURE: 'Closure', EVENT: 'School event' };
  let generation = 0;
  const filters = form(section, [branch, ['month', 'Month', { type: 'month', pattern: '[0-9]{4}-[0-9]{2}' }]],
    'Load calendar', load);
  filters.addEventListener('input', () => { generation++; view.replaceChildren(); });
  section.append(view);

  async function load(query) {
    const current = ++generation;
    view.replaceChildren();
    const data = await request(endpoint, query, crypto.randomUUID());
    if (current !== generation) return;
    const editor = element('div');
    const list = element('div');
    view.append(editor, list);
    let saving = false;

    async function save(fields, key) {
      if (saving || current !== generation) return;
      saving = true;
      try {
        await request(endpoint + '/entry', { branchId: query.branchId, ...fields }, key);
        if (current === generation) await load(query);
      } catch (error) {
        if (error.status === 409) throw new Error('This entry changed. Reload the calendar before editing it.');
        if (error.status === 404) throw new Error('Check that the dates fall within the selected academic year.');
        throw error;
      } finally {
        saving = false;
      }
    }

    function edit(entry) {
      editor.replaceChildren(element('h3', entry ? 'Edit entry' : 'Add an entry'));
      const node = form(editor, [
        ['yearId', 'Academic year', { choices: data.years.map(year => [year.id, year.code]) }],
        ['category', 'Type', { choices: Object.entries(labels) }],
        ['title', 'Title', { maxlength: 120 }],
        ['start', 'Start date', { type: 'date' }], ['end', 'End date', { type: 'date' }],
        ['description', 'Notes (optional)', { maxlength: 500, value: entry?.description || '' }]
      ], 'Save entry', (values, key) => {
        if (values.start > values.end) throw new Error('End date must be on or after the start date.');
        return save({ ...values, cancelled: false, revision: entry?.revision || 0,
          ...(entry && { id: entry.id }) }, key);
      });
      node.elements.start.value = entry?.start || query.month + '-01';
      node.elements.end.value = entry?.end || node.elements.start.value;
      if (entry) {
        for (const name of ['yearId', 'category', 'title']) node.elements.namedItem(name).value = entry[name];
      } else if (data.years.length === 1) {
        node.elements.yearId.value = data.years[0].id;
        if (data.years[0].start > node.elements.start.value) {
          node.elements.start.value = data.years[0].start;
          node.elements.end.value = data.years[0].start;
        }
      }
      node.elements.namedItem('title').focus();
    }

    if (data.years.length) list.append(button('Add entry', () => edit()));
    else list.append(element('p', 'There is no academic year for this month.'));
    if (!data.entries.length) list.append(element('p', 'No entries for this month.'));
    for (const entry of data.entries) {
      const item = element('div', '', { class: 'queue-item' });
      const dates = entry.start === entry.end ? entry.start : entry.start + ' to ' + entry.end;
      item.append(element('strong', entry.title), element('p', dates + ' · ' + labels[entry.category] +
        (entry.cancelled ? ' · Cancelled' : '')));
      if (entry.description) item.append(element('p', entry.description));
      if (!entry.cancelled) {
        const key = crypto.randomUUID();
        item.append(button('Edit entry', () => edit(entry)), button('Cancel entry', () => {
          if (confirm('Cancel ' + entry.title + '?')) {
            return save({ id: entry.id, revision: entry.revision, cancelled: true }, key);
          }
        }));
      }
      list.append(item);
    }
  }
}

function homework() {
  const section = card('Homework and assignments');
  const view = element('div');
  const path = '/v1/academic/homework';
  let generation = 0;
  const filters = form(section, [branch, ['month', 'Due month', { type: 'month', pattern: '[0-9]{4}-[0-9]{2}' }]],
    'Load assignments', query => load(query));
  filters.addEventListener('input', () => { generation++; view.replaceChildren(); });
  section.append(view);

  async function load(query, selected, feedback = '') {
    const current = ++generation;
    view.replaceChildren(element('p', feedback || 'Loading assignments…', { role: 'status' }));
    const data = await request(path, { ...query, ...(selected && { id: selected }) }, crypto.randomUUID());
    if (current !== generation) return;
    view.replaceChildren(element('p', feedback, { role: 'status' }));
    const editor = element('div');
    const list = element('div');
    const detail = element('div');
    const filter = element('select', '', { 'aria-label': 'Filter assignments' });
    for (const [value,label] of [['ALL','All assignments'],['OVERDUE','Overdue work'],['DRAFT','Drafts']]) {
      filter.append(element('option', label, { value }));
    }
    let saving = false;

    async function change(action, fields, key, message) {
      if (saving || current !== generation) return;
      saving = true;
      try {
        const saved = await request(path + '/change', { branchId: query.branchId, action, ...fields }, key);
        if (current === generation) {
          const scope = fields.due ? { ...query, month: fields.due.slice(0,7) } : query;
          filters.elements.month.value = scope.month;
          await load(scope, saved.id, message);
        }
      } catch (error) {
        if (error.status === 409) throw new Error('Reload to check for changes. Publishing also requires at least one eligible student.');
        if (error.status === 404) throw new Error('Check the class, academic year or student roster, then reload.');
        throw error;
      } finally {
        saving = false;
      }
    }

    function edit(item) {
      editor.replaceChildren(element('h3', item ? 'Edit draft' : 'New assignment'));
      if (!data.subjects.length) {
        editor.append(element('p', 'Assign a subject to a class in Teachers and timetable first.'));
        return;
      }
      const node = form(editor, [
        ['choice', 'Class and subject', { choices: data.subjects.map((subject, index) =>
          [String(index), [subject.class, subject.year, subject.subject].join(' · ')]) }],
        ['title', 'Title', { maxlength: 120 }],
        ['due', 'Due date', { type: 'date' }],
        ['instructions', 'Instructions', { multiline: true, rows: 4, maxlength: 2000 }]
      ], 'Save draft', ({ choice, ...fields }, key) => {
        const { groupId, subject } = data.subjects[Number(choice)];
        return change(item ? 'EDIT' : 'CREATE', { ...fields, groupId, subject,
          ...(item && { id: item.id, revision: item.revision }) }, key, 'Draft saved.');
      });
      node.elements.due.value = item?.due || query.month + '-01';
      if (item) {
        const choice = data.subjects.findIndex(subject => subject.groupId === item.groupId && subject.subject === item.subject);
        node.elements.choice.value = choice < 0 ? '' : String(choice);
        node.elements.namedItem('title').value = item.title;
        node.elements.instructions.value = item.instructions;
      }
      node.elements.namedItem('title').focus();
    }

    function display() {
      list.replaceChildren();
      const items = data.items.filter(item => filter.value === 'OVERDUE' ? item.overdue && item.completed < item.total :
        filter.value === 'DRAFT' ? !item.published : true);
      if (!items.length) list.append(element('p', 'No assignments in this view.'));
      for (const item of items) {
        const row = element('div', '', { class: 'queue-item' });
        const status = !item.published ? 'Draft' : item.completed + '/' + item.total + ' completed' +
          (item.overdue && item.completed < item.total ? ' · Overdue' : '');
        row.append(element('strong', item.title), element('p', [item.class,item.subject,item.due,status].join(' · ')),
          button('Open assignment', () => load(query, item.id)));
        list.append(row);
      }
    }

    view.append(button('New assignment', () => edit()), editor, filter, list, detail);
    filter.addEventListener('change', display);
    display();
    const item = data.items.find(entry => entry.id === selected);
    if (!item) return;
    detail.append(element('h3', item.title), element('p', item.instructions, { class: 'homework-instructions' }));
    const scope = { id: item.id, revision: item.revision };
    if (!item.published) {
      const key = crypto.randomUUID();
      detail.append(button('Edit draft', () => edit(item)), button('Publish assignment', () => {
        if (confirm('Publish this draft and capture the current class roster?')) {
          return change('PUBLISH', scope, key, 'Assignment published.');
        }
      }));
      return;
    }
    const students = data.students.map(student => {
      const label = element('label', student.name + ' · ' + student.number, { class: 'attendance-row' });
      const checkbox = element('input', '', { type: 'checkbox', 'aria-label': 'Completed for ' + student.number });
      checkbox.checked = student.completed;
      label.append(checkbox);
      detail.append(label);
      return { student, checkbox };
    });
    let lastMarks;
    let key;
    detail.append(button('Save completion', () => {
      const marks = students.filter(({ student, checkbox }) => student.completed !== checkbox.checked)
        .map(({ student, checkbox }) => ({ id: student.id, completed: checkbox.checked }));
      if (!marks.length) return;
      if (marks.length > 500) throw new Error('Save up to 500 changes at a time.');
      const fingerprint = JSON.stringify(marks);
      if (fingerprint !== lastMarks) key = crypto.randomUUID();
      lastMarks = fingerprint;
      return change('COMPLETE', { ...scope, marks }, key, 'Completion saved.');
    }));
  }
}

function teacher() {
  const section = card('My timetable');
  const view = element('div');
  const days = ['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'];
  form(section, [branch], 'Load timetable', async data => {
    view.replaceChildren();
    const result = await request('/v1/academic/teacher-workspace', data, crypto.randomUUID());
    view.append(element('h3', result.name));
    if (!result.periods.length) view.append(element('p', 'No periods are scheduled for your assignments.'));
    for (const period of result.periods) {
      const row = element('div', '', { class: 'queue-item' });
      row.append(element('strong', days[period.day - 1] + ' · ' + period.start + '–' + period.end),
        element('p', [period.subject, period.class, period.year, period.room].join(' · ')));
      view.append(row);
    }
  });
  section.append(view);
  attendance(true);
  homework();
  examinations(true);
}

let admissionStorageKey;

function owner() {
  const application = card('New application');
  const enrollment = card('Application progress');
  enrollment.append(element('p', 'Create an application to start.'));
  students();
  attendance();
  teachingPlan();
  examinations();
  academicCalendar();
  homework();
  const saved = sessionStorage.getItem(admissionStorageKey);
  if (saved) {
    const { branchId, application, index } = JSON.parse(saved);
    admissionProgress(enrollment, branchId, application, index);
  }
  form(application, [branch, ['groupId', 'Learning group ID', { pattern: uuid }],
    ['applicationNo', 'Application number', { maxlength: 64 }],
    ['applicantName', 'Applicant name', { maxlength: 200 }]], 'Save draft', async (data, key, output) => {
    const created = await request(admissions, data, key);
    application.querySelector('form').reset();
    admissionProgress(enrollment, data.branchId, created);
    selectTask(1);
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
  const progress = element('ol', '', { class: 'steps', 'aria-label': 'Admission progress' });
  section.append(progress);
  const current = element('div', '', { class: 'result', role: 'status' });
  let latest = created;
  show(current, latest);
  const actions = element('div');
  section.append(current, actions);
  function next(index) {
    sessionStorage.setItem(admissionStorageKey, JSON.stringify({ branchId, application: latest, index }));
    actions.replaceChildren();
    const step = steps[index];
    progress.replaceChildren(...['Draft', 'Submit', 'Review', 'Approve', 'Reserve seat', 'Enroll', 'Set up fees'].map((name, i) => {
      const item = element('li', name);
      if (i <= index) item.className = 'done';
      if (i === index + 1) item.setAttribute('aria-current', 'step');
      return item;
    }));
    if (!step) {
      actions.append(element('h3', 'Enrollment and fee setup complete'), button('New application', () => selectTask(0)));
      return;
    }
    actions.append(element('h3', 'Step ' + (index + 2) + ' of 7 · ' + step[1]));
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

function requestRelief() {
  const section = card('Fee reductions');
  section.append(element('p', 'Percentages use the original fee. Enter 10 for 10%. Approval is required before the balance changes.'));
  form(section, [branch, ['feeAccountId', 'Fee account ID', { pattern: uuid }],
    ['demandId', 'Fee demand ID', { pattern: uuid }],
    ['category', 'Category', { choices: [['CONCESSION','Concession'], ['DISCOUNT','Discount'], ['SCHOLARSHIP','Scholarship']] }],
    ['basis', 'Calculation', { choices: [['FIXED','Fixed amount'], ['PERCENT','Percentage of original fee']] }],
    ['value', 'Amount or percentage', { ...amount[2], maxlength: 20 }],
    ['reason', 'Reason or award reference', { maxlength: 250 }]
  ], 'Request approval', async (data, key, output) => {
    output.replaceChildren();
    if (Number(data.value) <= 0 || (data.basis === 'PERCENT' && Number(data.value) > 100)) {
      throw new Error('Enter a positive amount or a percentage up to 100.');
    }
    try {
      show(output, await request('/v1/finance/relief', data, key));
    } catch (error) {
      if (error.status === 409) throw new Error('Check the outstanding amount and any pending request in this category.');
      throw error;
    }
  });
}

function cashier() {
  form(card('Record cash collection'), [branch, ['feeAccountId', 'Fee account ID', { pattern: uuid }],
    ['cashReference', 'Cash reference', { maxlength: 64, pattern: '[A-Za-z0-9][A-Za-z0-9._\\/\\-]{0,63}' }],
    amount], 'Record collection', async (data, key, output) => show(output, await request(cash, data, key)));
  form(card('Request allocation'), [branch, payment, ['demandId', 'Fee demand ID', { pattern: uuid }],
    amount, date], 'Request allocation', async ({ paymentId, ...data }, key, output) =>
    show(output, await request(cash + '/' + paymentId + '/allocation-requests', data, key)));
  requestRelief();
}

function receiptText(result, paymentId) {
  const fields = ['paymentId', 'receiptNumber', 'receiptId', 'journalId', 'amount', 'currency'];
  if (result.status !== 'SETTLED' || result.paymentId !== paymentId ||
      fields.some(field => typeof result[field] !== 'string' || !result[field].trim() ||
        /[\r\n]/.test(result[field]))) return null;
  return [
    'eTutor | Cash receipt',
    'STAGING COPY - Synthetic data only',
    '',
    'Receipt number: ' + result.receiptNumber,
    'Amount received: ' + result.currency + ' ' + result.amount,
    'Payment status: Settled',
    '',
    'Payment ID: ' + result.paymentId,
    'Receipt ID: ' + result.receiptId,
    'Journal ID: ' + result.journalId,
    '',
    'This confirms cash collection. Fee allocation is a separate step.'
  ].join('\r\n');
}

function showSettlement(output, result, paymentId) {
  show(output, result);
  const receipt = receiptText(result, paymentId);
  if (!receipt) return;
  output.append(button('Download receipt (.txt)', () => {
    const link = element('a', '', {
      download: 'receipt-' + result.receiptNumber.replace(/[^a-zA-Z0-9_-]/g, '_') + '.txt',
      href: URL.createObjectURL(new Blob([receipt], { type: 'text/plain;charset=utf-8' }))
    });
    link.click();
    setTimeout(() => URL.revokeObjectURL(link.href), 30000);
  }));
}

function feeStatement() {
  const section = card('Fee balance and payments');
  form(section, [branch, ['feeAccountId', 'Fee account ID', { pattern: uuid }]], 'View statement',
    async (data, _, output) => {
      output.replaceChildren();
      const view = element('div');
      output.append(view);
      async function loadPage(cursor) {
        const query = new URLSearchParams(data);
        if (cursor) query.set('afterPaymentId', cursor);
        const result = await request('/v1/finance/fee-statement?' + query);
        show(view, result);
        view.append(element('h3', 'Fee demands'));
        if (!result.demands.length) view.append(element('p', 'No fees have been raised.'));
        for (const demand of result.demands) {
          const row = element('div', '', { class: 'queue-item' });
          show(row, demand);
          view.append(row);
        }
        view.append(element('h3', 'Concessions, discounts and scholarships'));
        if (!result.adjustments?.length) view.append(element('p', 'No fee reduction requests.'));
        for (const award of result.adjustments || []) {
          const row = element('div', '', { class: 'queue-item' });
          show(row, award);
          if (award.basis === 'PERCENT') row.append(element('p', award.value + '% of the original fee'));
          if (award.canReview) {
            const controls = element('div');
            for (const decision of ['APPROVED', 'REJECTED']) {
              const label = decision === 'APPROVED' ? 'Approve' : 'Reject';
              const key = crypto.randomUUID();
              controls.append(button(label, async () => {
                if (!confirm(label + ' ' + award.category.toLowerCase() + ' of ' + result.currency + ' ' + award.amount + '?')) return;
                controls.hidden = true;
                try {
                  await request('/v1/finance/relief/decision', { ...data, requestId: award.requestId, decision }, key);
                } catch (error) {
                  controls.hidden = false;
                  if (error.status === 409) throw new Error('The balance or request changed. Reload the statement before deciding.');
                  throw error;
                }
                view.replaceChildren(element('p', 'Decision saved. Reload the statement if the balance does not refresh.'));
                await loadPage(cursor);
              }));
            }
            row.append(controls);
          }
          view.append(row);
        }
        view.append(element('h3', 'Cash payments'),
          element('p', 'Applied payments and approved fee reductions both reduce the outstanding balance.'));
        if (!result.payments.length) view.append(element('p', 'No cash payments on this page.'));
        for (const payment of result.payments) {
          const row = element('div', '', { class: 'queue-item' });
          showSettlement(row, payment, payment.paymentId);
          view.append(row);
        }
        if (cursor) view.append(button('Latest payments', () => loadPage()));
        if (result.nextPaymentId) view.append(button('Older payments', () => loadPage(result.nextPaymentId)));
      }
      await loadPage();
    });
}

function approver() {
  feeStatement();
  form(card('Approve cash collection'), [branch, payment, date], 'Approve collection',
    async ({ paymentId, ...data }, key, output) => {
      output.replaceChildren();
      const result = await request(cash + '/' + paymentId + '/approval', data, key);
      showSettlement(output, result, paymentId);
    });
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

let stopInbox;
function notifications(user) {
  const section = card('Notifications');
  const feedback = element('p', '', { role: 'status' });
  const feed = element('div');
  const choices = [['ALL','Inbox'], ['UNREAD','Unread'], ['SNOOZED','Snoozed']];
  if (user.workspace === 'admissions') choices.push(['ADMISSION','Admissions'], ['ABSENCE','Absences']);
  else {
    if (user.workspace === 'approver') choices.push(['FEES','Fee reminders']);
    choices.push(['PAYMENT','Payment confirmations']);
  }
  let active;
  let stopped = false;
  let generation = 0;
  let loading = false;
  const filter = form(section, [branch, ['category', 'Show', { choices }]], 'Refresh inbox',
    data => refresh({ ...data, offset: 0 }));
  filter.elements.category.value = 'ALL';
  section.append(feedback, feed);
  filter.addEventListener('input', () => {
    generation++;
    loading = false;
    active = null;
    feedback.textContent = 'Refresh to load this selection.';
    feed.replaceChildren();
    const links = document.querySelector('nav').children;
    links[links.length - 1].textContent = 'Notifications';
  });
  const titles = { ADMISSION: 'Admission update', PAYMENT: 'Payment confirmed', ABSENCE: 'Student absent',
    OVERDUE: 'Fee overdue', DUE_TODAY: 'Fee due today', DUE_SOON: 'Fee due within 7 days', UPCOMING: 'Upcoming fee' };

  async function refresh(query, action = 'LIST', key, automatic = false) {
    if (stopped || (loading && automatic)) return;
    const current = ++generation;
    loading = true;
    const nav = document.querySelector('nav');
    const badge = nav.children[nav.children.length - 1];
    const changed = active && active.branchId !== query.branchId;
    if (changed) {
      active = null;
      feed.replaceChildren();
      badge.textContent = 'Notifications';
    }
    try {
      const page = await request('/v1/notifications', { ...query, action, key }, crypto.randomUUID());
      if (stopped || current !== generation) return;
      active = query;
      badge.textContent = 'Notifications' + (page.unread ? ' (' + page.unread + ')' : '');
      if (automatic && (section.hidden || feed.contains(document.activeElement))) return;
      feedback.textContent = page.unread + ' unread in this branch · ' + page.total + ' matching · Updated ' +
        new Date().toLocaleTimeString();
      feed.replaceChildren();
      if (!page.items.length) feed.append(element('p', query.offset ? 'No more notifications.' : 'No notifications in this view.'));
      for (const item of page.items) {
        const row = element('div', '', { class: 'queue-item' });
        const facts = element('div', '', { class: 'result' });
        show(facts, item);
        row.append(element('strong', (item.snoozed ? 'Snoozed · ' : item.seen ? '' : 'Unread · ') +
          (titles[item.kind] || titles[item.status])), facts);
        if (item.snoozed) row.append(button('Restore', () => refresh(query, 'UNREAD', item.key)));
        else row.append(button(item.seen ? 'Mark unread' : 'Mark read', () =>
          refresh(query, item.seen ? 'UNREAD' : 'READ', item.key)),
          button('Remind tomorrow', () => refresh(query, 'SNOOZE', item.key)));
        feed.append(row);
      }
      if (query.offset) feed.append(button('Previous page', () => refresh({ ...query, offset: query.offset - 25 })));
      if (query.offset + 25 < page.total) feed.append(button('Next page', () => refresh({ ...query, offset: query.offset + 25 })));
    } catch (error) {
      if (stopped || current !== generation) return;
      feedback.textContent = 'Inbox unavailable. Refresh to try again.';
      if ([401,403,404].includes(error.status)) {
        active = null;
        feed.replaceChildren();
        badge.textContent = 'Notifications';
      }
      if (!automatic) throw error;
    } finally {
      if (current === generation) loading = false;
    }
  }
  const poll = () => {
    if (active && !document.hidden) void refresh(active, 'LIST', undefined, true);
  };
  const timer = setInterval(poll, 60000);
  stopInbox = () => { stopped = true; clearInterval(timer); };
  return () => { if (!section.hidden) poll(); };
}

let selectTask;
function dashboard(user) {
  const openInbox = user.workspace === 'teacher' ? () => {} : notifications(user);
  const tasks = [...workspace.children];
  const nav = element('nav', '', { 'aria-label': 'Tasks' });
  const home = element('div', '', { class: 'home' });
  const descriptions = {
    'admissions': ['Enter student and class details to save a draft.', 'Resume the latest application in this tab, from submission to fee setup.', 'Search by name or student number and update guardian details.', 'Mark a class, check absences or review a monthly report.', 'Manage teachers, assign subjects and build a weekly class timetable.', 'Schedule exams, record marks and publish report cards.', 'View and manage holidays, closures and school events.', 'Publish homework and track student completion.'],
    'teacher': ['View your scheduled lessons.', 'Mark attendance for your assigned classes.', 'Assign homework and track completion.', 'Enter marks for your assigned classes and subjects.'],
    'cashier': ['Record a payment against a student fee account.', 'Apply an approved payment to a fee demand.', 'Request a concession, discount or scholarship.'],
    'approver': ['Review fee reductions, balances, payments and receipts.', 'Confirm a cash payment using its payment ID.', 'Review pending allocations for a branch.']
  };
  const names = ['Dashboard', ...tasks.map(task => task.querySelector('h2').textContent)];
  selectTask = index => {
    home.hidden = index !== -1;
    tasks.forEach((task, i) => { task.hidden = i !== index; });
    [...nav.children].forEach((link, i) => {
      if (i === index + 1) link.setAttribute('aria-current', 'page');
      else link.removeAttribute('aria-current');
    });
    title.textContent = names[index + 1];
    notice.textContent = '';
    title.focus();
    openInbox();
  };
  names.forEach((name, i) => nav.append(button(name, () => selectTask(i - 1))));
  tasks.forEach((task, i) => {
    const name = names[i + 1];
    const description = name === 'My access' ? 'See your workspaces and assigned branches.' :
      name === 'Invite an administrator' ? 'Send a school administrator invitation.' :
      descriptions[user.workspace][i] ?? 'Choose a branch for updates. Snoozed reminders return tomorrow (India time).';
    const link = element('button', '', { type: 'button' });
    link.append(element('span', '0' + (i + 1) + '     →'), element('strong', names[i+1]), element('span', description));
    link.onclick = () => selectTask(i);
    home.append(link);
    task.insertBefore(element('p', description), task.firstChild.nextSibling);
  });
  workspace.prepend(home);
  workspace.before(nav);
  selectTask(user.workspace === 'admissions' && sessionStorage.getItem(admissionStorageKey) ? 1 : -1);
}

function staffAccess(user) {
  const section = card('My access');
  section.append(element('p', 'Workspaces: ' + user.roles.map(role => role.label).join(', ')));
  section.append(element('p', 'Staff membership ID: ' + user.membershipId));
  section.append(element('h3', 'Assigned branches'));
  if (!user.branches.length) section.append(element('p', 'No branches are assigned to you.'));
  else {
    const list = element('ul');
    for (const entry of user.branches) list.append(element('li', entry.name + ' (' + entry.code + ')'));
    section.append(list);
  }
  if (user.permissions.includes('iam.branch.manage')) {
    form(section, [branch, ['membershipId', 'Staff membership ID', { pattern: uuid }],
      ['decision', 'Branch access', { choices: [['grant', 'Grant access'], ['revoke', 'Revoke access']] }]],
    'Save branch access', async ({ branchId, membershipId, decision }, key, output) => {
      const result = await request('/v1/institution/staff-access/branch',
        { branchId, membershipId, enabled: decision === 'grant' }, key);
      output.textContent = result.enabled ? 'Branch access granted.' : 'Branch access revoked.';
    });
  }
  if (user.permissions.includes('iam.admin.invite')) {
    form(card('Invite an administrator'), [['email', 'Email address', { type: 'email', maxlength: 254 }]],
      'Create invitation', async (data, key, output) => {
        const invitation = await request('/v1/institution/admin-invitations', data, key);
        output.textContent = 'Invitation ' + invitation.status.toLowerCase() + ' · ' + invitation.invitationId;
      });
  }
}

title.tabIndex = -1;
function render(user, selected = user?.roles[0]) {
  stopInbox?.();
  document.querySelector('nav')?.remove();
  account.replaceChildren();
  workspace.replaceChildren();
  if (user) {
    admissionStorageKey = 'etutor-admission:' + user.tenantId + ':' + user.membershipId;
    branch[2].choices = user.branches.map(entry => [entry.id, entry.name + ' (' + entry.code + ')']);
    if (user.roles.length > 1) {
      const picker = element('select', '', { 'aria-label': 'Workspace' });
      for (const role of user.roles) picker.append(element('option', role.label, { value: role.id }));
      picker.value = selected.id;
      picker.addEventListener('change', () => render(user, user.roles.find(role => role.id === picker.value)));
      account.append(picker);
    } else {
      account.append(element('span', selected.label));
    }
    if (user.displayName) account.append(element('span', user.displayName));
    account.append(button('Sign out', async () => {
      await request('/sign-out', {});
      sessionStorage.removeItem(admissionStorageKey);
      render(null);
    }));
    ({ admissions: owner, cashier, approver, teacher })[selected.id]();
    staffAccess(user);
    dashboard({ ...user, workspace: selected.id });
    return;
  }
  title.textContent = 'School operations';
  card('Sign in').append(button('Sign in to eTutor', async () => {
    const signIn = await request('/auth/start', {});
    window.location.assign(signIn.location);
  }));
}

try {
  const session = await request('/session');
  render(session.user);
  const params = new URLSearchParams(window.location.search);
  if (params.has('sign-in')) {
    notice.textContent = {
      retry: 'Sign-in could not be completed. Start a fresh sign-in.',
      denied: 'This account has no active eTutor workspace.',
      unavailable: 'Sign-in is unavailable. Check the identity provider and staging API.'
    }[params.get('sign-in')] ?? '';
    window.history.replaceState(null, '', '/');
  } else if (session.detail) {
    notice.textContent = session.detail;
  }
} catch (error) {
  render(null);
  notice.textContent = error.message;
}
