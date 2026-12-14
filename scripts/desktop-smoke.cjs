const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { once } = require('node:events');
const { setTimeout: delay } = require('node:timers/promises');
const { app, BrowserWindow, dialog, ipcMain, Menu } = require('electron');

const userData = process.argv[2];
assert.ok(userData);
app.setPath('userData', userData);
const dataFile = path.join(userData, 'data.json');
const reportFile = path.join(userData, 'test-report.md');
const panelHeightCap = 500;
const legacy = { settings: { size: { w: 340, h: panelHeightCap } }, todos: [
  { id: 'legacy-1', text: '合成旧待办', section: 'study', done: false },
  { id: 'old', text: '往日待办', day: '2020-01-01', section: 'work', done: false },
  { id: 'parent', text: '已完成父项', day: '2020-01-01', section: 'study', done: true, doneAt: '2020-01-03T12:00:00' },
  { id: 'child', text: '未完成子项', day: '2020-01-01', section: 'study', done: false, parentId: 'parent' },
] };
const snoozes = [];
ipcMain.on('widget:post', (_event, msg) => {
  if (msg.action === 'snooze') snoozes.push(msg.minutes);
});
fs.writeFileSync(dataFile, JSON.stringify(legacy));
let reportRequested = false;
dialog.showSaveDialog = async (_window, options) => {
  assert.equal(path.extname(options.defaultPath), '.md');
  reportRequested = true;
  return { canceled: false, filePath: reportFile };
};

async function waitFor(check, label) {
  for (let i = 0; i < 100; i++) {
    if (await check()) return;
    await delay(50);
  }
  throw new Error(`Timed out waiting for ${label}`);
}

app.on('browser-window-created', (_event, widget) => {
  const { webContents } = widget;
  const run = (code) => webContents.executeJavaScript(code);
  webContents.once('did-finish-load', async () => {
    try {
      await waitFor(() => run('!!window.expandApp'), 'renderer boot');
      assert.equal(await run('typeof require'), 'undefined');
      const idsIn = (list) => run(`Array.from(document.querySelectorAll('#${list} .item'), row => row.dataset.id).sort()`);
      assert.deepEqual(await idsIn('todayGroups'), ['child', 'legacy-1', 'old']);
      assert.deepEqual(await idsIn('historyList'), ['parent']);
      assert.match(await run('document.querySelector(".day-title").textContent'), /1月3日/);
      assert.equal(await run('document.querySelector("#miniBadge").textContent'), '3');
      await run(`document.querySelector('[data-act="del"][data-id="parent"]').click()`);
      assert.deepEqual(await idsIn('todayGroups'), ['child', 'legacy-1', 'old']);
      await run(`
        document.querySelector('#toastAction').click();
        document.querySelector('[data-act="toggle"][data-id="old"]').click();
      `);
      assert.ok(await run(`!!document.querySelector('#todayGroups .item.done[data-id="old"]')`));
      assert.deepEqual(await idsIn('historyList'), ['parent']);
      assert.equal(await run('document.querySelector("#errbar").textContent'), '');
      await waitFor(() => run('document.querySelector("#miniCurious").naturalWidth > 0'), 'pet image');
      await waitFor(() => widget.getSize()[0] === 340 && widget.getSize()[1] < panelHeightCap, 'compact panel');
      const compactHeight = widget.getSize()[1];
      await run(`document.querySelector('[data-tab="history"]').click()`);
      await waitFor(() => widget.getSize()[1] < compactHeight, 'shorter history panel');
      await run(`document.querySelector('[data-tab="today"]').click()`);
      await waitFor(() => widget.getSize()[1] === compactHeight, 'restore today height');
      await run(`
        for (let i = 0; i < 12; i++) {
          document.querySelector('#todoInput').value = '临时高度测试 ' + i;
          document.querySelector('[data-act="add"]').click();
        }
      `);
      await waitFor(() => widget.getSize()[1] === panelHeightCap, 'panel height cap');
      assert.ok(await run(`(() => {
        const list = document.querySelector('#bodyScroll');
        list.scrollTop = list.scrollHeight;
        return list.scrollTop > 0;
      })()`));
      await run(`
        const temporaryIds = Array.from(document.querySelectorAll('#todayGroups .item'))
          .filter(row => row.textContent.includes('临时高度测试')).map(row => row.dataset.id);
        for (const id of temporaryIds) document.querySelector('[data-act="del"][data-id="' + id + '"]').click();
      `);
      await waitFor(() => widget.getSize()[1] === compactHeight, 'panel shrinks after deletion');
      assert.equal(await run('document.querySelector("#petSizeSelect").value'), '100');
      const setPetSize = (scale) => run(`
        (() => {
          const select = document.querySelector('#petSizeSelect');
          select.value = ${scale};
          select.dispatchEvent(new Event('change', { bubbles: true }));
        })();
      `);
      async function checkPetSize(scale) {
        const width = 192 * scale / 100;
        const height = Math.round(126 * scale / 100);
        await waitFor(() => {
          const [actualWidth, actualHeight] = widget.getSize();
          return actualWidth === width && actualHeight === height;
        }, `${scale}% pet window`);
        assert.equal(await run('document.querySelector(".mini-content").getBoundingClientRect().width'), width);
      }
      async function checkPoseBounds() {
        const poses = await run(`Array.from(document.querySelectorAll('.mini-cat'), (image) => {
          const rect = image.getBoundingClientRect();
          return {
            id: image.id,
            fits: rect.left >= 0 && rect.right <= innerWidth && rect.top >= 0 && rect.bottom <= innerHeight,
            aspectPreserved: Math.abs(rect.width / rect.height - image.naturalWidth / image.naturalHeight) < .05,
            width: rect.width,
          };
        })`);
        for (const { id, fits, aspectPreserved } of poses) {
          assert.ok(fits && aspectPreserved, `${id} fits the window at its original aspect ratio`);
        }
        const byID = Object.fromEntries(poses.map(pose => [pose.id, pose.width]));
        assert.ok(byID.miniBack > byID.miniCurious * 1.8, 'the extended sleep pose has room to spread out');
      }
      await run(`
        document.querySelector('[data-section="life"]').click();
        document.querySelector('#todoInput').value = 'Windows 测试';
        document.querySelector('[data-act="add"]').click();
        for (const row of document.querySelectorAll('#todayGroups .item')) {
          if (row.textContent.includes('Windows 测试')) row.querySelector('[data-act="toggle"]').click();
        }
      `);
      await waitFor(() => widget.getSize()[1] > compactHeight, 'panel grows after adding a task');
      const expandedSize = widget.getSize();
      await run('window.collapseApp()');
      await checkPetSize(100);
      await checkPoseBounds();
      for (const scale of [75, 150]) {
        await run('window.expandApp()');
        await waitFor(() => widget.getSize().every((n, i) => n === expandedSize[i]), 'expanded window');
        await setPetSize(scale);
        await waitFor(() => JSON.parse(fs.readFileSync(dataFile, 'utf8')).settings.petScale === scale, 'saved pet size');
        assert.deepEqual(widget.getSize(), expandedSize);
        await run(`document.querySelector('[data-act="collapse"]').click()`);
        await checkPetSize(scale);
        await checkPoseBounds();
      }
      const saved = JSON.parse(fs.readFileSync(dataFile, 'utf8'));
      assert.ok(saved.todos.some((t) => t.id === 'legacy-1'));
      assert.ok(saved.todos.some((t) => t.text === 'Windows 测试' && t.done && t.section === 'life'));
      assert.ok(saved.todos.some((t) => t.id === 'child' && t.parentId === 'parent'));
      assert.ok(saved.collapsed);
      const reloaded = once(webContents, 'did-finish-load');
      webContents.reloadIgnoringCache();
      await reloaded;
      await waitFor(() => run('document.querySelector("#app")?.classList.contains("collapsed")'), 'reload persisted state');
      await checkPetSize(150);
      await run(`
        document.querySelector('#miniCurious').dispatchEvent(new MouseEvent('mousedown', { bubbles: true }));
        document.querySelector('#miniCurious').dispatchEvent(new MouseEvent('mouseup', { bubbles: true }));
      `);
      await waitFor(() => widget.getSize().every((n, i) => n === expandedSize[i]), 'expanded window');
      assert.equal(await run('document.querySelector("#petSizeSelect").value'), '150');
      assert.ok(await run('document.querySelector("#todayGroups").textContent.includes("Windows 测试")'));
      assert.equal(await run('document.querySelector(".seg .on").textContent'), '生活');
      const panel = await run(`
        (() => {
          const card = document.querySelector('.card');
          const tabs = document.querySelector('.tabs');
          const checkbox = document.querySelector('#todayGroups .check');
          card.scrollLeft = card.scrollWidth;
          const left = card.getBoundingClientRect().left;
          return {
            scrollLeft: card.scrollLeft,
            tabsVisible: tabs.getBoundingClientRect().left > left,
            checkboxVisible: checkbox.getBoundingClientRect().left > left,
          };
        })();
      `);
      assert.deepEqual(panel, { scrollLeft: 0, tabsVisible: true, checkboxVisible: true });
      for (const [action, count] of [['skip-reminder', 0], ['dismiss-reminder', 1], ['snooze', 1]]) {
        webContents.send('widget:event', 'reminder');
        await waitFor(() => run('!!document.querySelector("#reminder.show")'), 'reminder overlay');
        assert.ok(await run(`Array.from(document.querySelectorAll('.reminder-actions button')).every(b => b.scrollWidth <= b.clientWidth)`));
        await run(`document.querySelector('[data-act="${action}"]').click()`);
        await checkPetSize(150);
        assert.ok(await run(`!document.querySelector('#reminder.show')`));
        const state = JSON.parse(fs.readFileSync(dataFile, 'utf8'));
        assert.ok(state.collapsed);
        assert.equal(state.meta.drinks.n, count);
        assert.deepEqual(snoozes, action === 'snooze' ? [10] : []);
      }
      await run(`
        window.expandApp();
        document.querySelector('[data-tab="report"]').click();
        document.querySelector('[data-act="gen-report"]').click();
        document.querySelector('[data-act="export-report"]').click();
      `);
      await waitFor(() => fs.existsSync(reportFile) && fs.statSync(reportFile).size > 0, 'Markdown file');
      assert.ok(reportRequested);
      const markdown = fs.readFileSync(reportFile, 'utf8');
      assert.match(markdown, /生活 1 项/);
      assert.match(markdown, /## 生活\n1\. Windows 测试/);
      assert.match(markdown, /## 工作\n1\. 往日待办/);
      assert.equal(JSON.parse(fs.readFileSync(dataFile, 'utf8')).reports.at(-1).stats.life, 1);
      assert.equal(BrowserWindow.getAllWindows().length, 1);
      // Intercept just the two idle timers so the smoke test can check their
      // delays and cancellation without adding a minute to every run.
      const idleCollapse = await run(`(() => {
        const originalSetTimeout = window.setTimeout;
        const originalClearTimeout = window.clearTimeout;
        const timers = new Map();
        let nextId = -1;
        window.setTimeout = (callback, ms, ...args) => {
          if (ms !== 30000 && ms !== 60000) return originalSetTimeout(callback, ms, ...args);
          const id = nextId--;
          timers.set(id, { callback, ms });
          return id;
        };
        window.clearTimeout = (id) => id < 0 ? timers.delete(id) : originalClearTimeout(id);
        try {
          const select = document.querySelector('#idleCollapseSelect');
          const mini = document.querySelector('#miniCurious');
          const openPet = () => {
            for (const type of ['mousedown', 'mouseup']) {
              mini.dispatchEvent(new MouseEvent(type, { bubbles: true }));
            }
          };
          window.collapseApp();
          openPet();
          const [first] = timers.entries().next().value;
          const initialDelay = timers.get(first).ms;
          document.querySelector('[data-tab="today"]').click();
          const clickReset = timers.size === 1 && !timers.has(first);
          select.value = '60';
          select.dispatchEvent(new Event('change', { bubbles: true }));
          const [selectedTimer] = timers.values();
          const selectedDelay = timers.size === 1 && selectedTimer.ms;
          window.collapseApp();
          const cleared = timers.size === 0;
          openPet();
          const [reopenedTimer] = timers.values();
          reopenedTimer.callback();
          return { initialDelay, clickReset, selectedDelay, cleared, pending: timers.size };
        } finally {
          window.setTimeout = originalSetTimeout;
          window.clearTimeout = originalClearTimeout;
        }
      })()`);
      assert.deepEqual(idleCollapse, {
        initialDelay: 30000, clickReset: true, selectedDelay: 60000, cleared: true, pending: 0,
      });
      await checkPetSize(150);
      await waitFor(() => {
        const state = JSON.parse(fs.readFileSync(dataFile, 'utf8'));
        return state.collapsed && state.settings.idleCollapseSeconds === 60;
      }, 'persisted automatic collapse and timeout setting');
      const originalPopup = Menu.prototype.popup;
      const contextMenus = [];
      Menu.prototype.popup = function (options) {
        contextMenus.push({ items: this.items, window: options.window });
      };
      try {
        widget.show();
        widget.focus();
        for (const type of ['mouseDown', 'mouseUp']) {
          webContents.sendInputEvent({ type, x: 80, y: 100, button: 'right', clickCount: 1 });
        }
        await waitFor(() => contextMenus.length, 'pet context menu');
        assert.deepEqual(contextMenus.map(({ items }) => items.map((item) => item.label)), [['退出']]);
        assert.equal(contextMenus[0].window, widget);
      } finally {
        Menu.prototype.popup = originalPopup;
      }
      console.log('PASS: preload, carryover, split tasks, life category, persistence, adaptive panel height, three pet sizes, panel alignment, all reminder actions, Markdown export, automatic idle collapse, pet quit menu');
      contextMenus[0].items[0].click({}, widget, webContents);
    } catch (error) {
      console.error(error);
      app.exit(1);
    }
  });
});

require('../apps/windows/main.cjs');
