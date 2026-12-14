const { app, BrowserWindow, Menu, Tray, clipboard, dialog, ipcMain, nativeImage, screen, shell } = require('electron');
const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');

const title = '任务喵';
const margin = 24;
const expanded = { width: 396, height: 600 };
const petBaseSize = { width: 192, height: 126 };
const webFile = path.join(__dirname, app.isPackaged ? 'web' : '../shared/web', 'index.html');
const iconFile = path.join(__dirname, app.isPackaged ? 'app-icon.png' : '../../design/app-icon.png');
const storeFile = path.join(app.getPath('userData'), 'data.json');
const positionFile = path.join(app.getPath('userData'), 'window.json');

let widget;
let tray;
let quitting = false;
let reminderTimer;
let reminderMinutes = 30;
let positionTimer;
let storeReadable = true;
let exporting = false;
let isPetCollapsed = false;
let petTravelTimer;
let automaticPosition = false;

function readJSON(file) {
  try {
    return JSON.parse(fs.readFileSync(file, 'utf8').replace(/^\uFEFF/, ''));
  } catch (error) {
    if (error.code === 'ENOENT') return null;
    throw error;
  }
}

function writeAtomic(file, contents) {
  const temp = `${file}.tmp`;
  fs.mkdirSync(path.dirname(file), { recursive: true });
  try {
    fs.writeFileSync(temp, contents, 'utf8');
    fs.renameSync(temp, file);
  } finally {
    fs.rmSync(temp, { force: true });
  }
}

function clamp(value, min, max, fallback) {
  return Number.isFinite(value) ? Math.max(min, Math.min(max, Math.round(value))) : fallback;
}

function fit(bounds, area) {
  const width = Math.min(bounds.width, area.width);
  const height = Math.min(bounds.height, area.height);
  return {
    width, height,
    x: clamp(bounds.x, area.x, area.x + area.width - width, area.x),
    y: clamp(bounds.y, area.y, area.y + area.height - height, area.y),
  };
}

function topRight(size) {
  const area = screen.getPrimaryDisplay().workArea;
  return fit({ ...size, x: area.x + area.width - size.width - margin, y: area.y + margin }, area);
}

function startBounds() {
  let saved;
  try { saved = readJSON(positionFile); } catch (error) { console.warn('Window position:', error.message); }
  if (!Number.isInteger(saved?.right) || !Number.isInteger(saved?.top)) return topRight(expanded);
  const anchor = { x: saved.right - 1, y: saved.top };
  const display = screen.getAllDisplays().find(({ workArea: area }) => (
    anchor.x >= area.x && anchor.x < area.x + area.width && anchor.y >= area.y && anchor.y < area.y + area.height
  ));
  if (!display) return topRight(expanded);
  return fit({ ...expanded, x: saved.right - expanded.width, y: saved.top }, display.workArea);
}

function persistPosition() {
  clearTimeout(positionTimer);
  if (!widget || widget.isDestroyed() || automaticPosition) return;
  const { x, y, width } = widget.getBounds();
  try {
    writeAtomic(positionFile, JSON.stringify({ right: x + width, top: y }));
  } catch (error) {
    console.warn('Window position:', error.message);
  }
}

function resize(msg) {
  const bounds = widget.getBounds();
  let width, height;
  if (msg.action === 'resizePet') {
    if (![75, 100, 150].includes(msg.scale)) return;
    width = Math.round(petBaseSize.width * msg.scale / 100);
    height = Math.round(petBaseSize.height * msg.scale / 100);
  } else {
    width = clamp(msg.w, 340, 900, expanded.width);
    height = clamp(msg.h, 300, 1200, expanded.height);
  }
  stopPetTravel();
  isPetCollapsed = msg.action === 'resizePet';
  const area = screen.getDisplayMatching(bounds).workArea;
  const x = msg.action === 'size' ? bounds.x : bounds.x + bounds.width - Math.min(width, area.width);
  widget.setBounds(fit({ x, y: bounds.y, width, height }, area));
}

function notify(event, detail) {
  if (!widget.isDestroyed()) widget.webContents.send('widget:event', event, detail);
}

function stopPetTravel() {
  clearInterval(petTravelTimer);
}

function startPetTravel({ id, kind }) {
  if (!Number.isSafeInteger(id) || !['bed', 'patrol'].includes(kind)) return;
  stopPetTravel();
  const tell = (direction) => notify('petTravel', { id, direction });
  if (!isPetCollapsed || !widget.isVisible()) { tell('done'); return; }
  const bounds = widget.getBounds();
  const area = screen.getDisplayMatching(bounds).workArea;
  const left = area.x + margin;
  const right = area.x + area.width - bounds.width - margin;
  if (right <= left) { tell('done'); return; }
  const anchor = clamp(bounds.x, left, right, left);
  const towardRight = anchor - left < right - anchor;
  const roundTrip = kind === 'patrol';
  const range = Math.round(area.width / 3);
  const destination = roundTrip
    ? clamp(anchor + (towardRight ? range : -range), left, right, anchor)
    : (towardRight ? left : right);
  const distance = Math.abs(destination - bounds.x);
  if (distance <= 2) { tell('done'); return; }
  persistPosition();
  automaticPosition = true;
  const duration = Math.min(6000, Math.max(350, distance / .115));
  const began = performance.now();
  let returning = false;
  tell(destination > bounds.x ? 'right' : 'left');
  petTravelTimer = setInterval(() => {
    if (!isPetCollapsed || !widget.isVisible()) { stopPetTravel(); return; }
    const progress = (performance.now() - began) / duration;
    if (roundTrip && progress >= 1 && !returning) {
      returning = true;
      tell(destination > bounds.x ? 'left' : 'right');
    }
    const position = returning ? Math.min(1, progress - 1) : Math.min(1, progress);
    const from = returning ? destination : bounds.x;
    const to = returning ? anchor : destination;
    const fitted = fit({ ...bounds, x: from + (to - from) * position }, area);
    widget.setPosition(fitted.x, fitted.y);
    if (progress >= (roundTrip ? 2 : 1)) { stopPetTravel(); tell('done'); }
  }, 1000 / 30);
}

function remind() {
  widget.showInactive();
  notify('reminder');
  shell.beep();
}

function schedule(minutes) {
  clearTimeout(reminderTimer);
  reminderMinutes = minutes;
  if (minutes > 0) reminderTimer = setInterval(remind, minutes * 60_000);
}

async function exportReport({ text, filename }) {
  if (typeof text !== 'string' || exporting) return;
  exporting = true;
  const stem = typeof filename === 'string' ? filename.replace(/\.md$/i, '').replace(/[<>:"/\\|?*\x00-\x1f]/g, '_').trim() : '';
  try {
    const result = await dialog.showSaveDialog(widget, {
      title: '导出 Markdown 周报',
      defaultPath: path.join(app.getPath('desktop'), `${stem || '周报'}.md`),
      filters: [{ name: 'Markdown', extensions: ['md'] }],
    });
    if (!result.canceled && result.filePath) await fs.promises.writeFile(result.filePath, text, 'utf8');
  } catch (error) {
    console.warn('Report export:', error.message);
    notify('error', '周报导出失败，请检查保存路径后重试。');
  } finally {
    exporting = false;
  }
}

function isWidget(event) {
  return event.sender === widget?.webContents && event.senderFrame === widget.webContents.mainFrame
    && event.senderFrame.url === pathToFileURL(webFile).href;
}

function registerBridge() {
  ipcMain.on('widget:load', (event) => {
    if (!isWidget(event)) {
      event.returnValue = { json: null };
      return;
    }
    try {
      const data = readJSON(storeFile);
      if (data !== null && (typeof data !== 'object' || Array.isArray(data))) throw new Error('Invalid data format');
      storeReadable = true;
      event.returnValue = { json: JSON.stringify(data) };
    } catch (error) {
      storeReadable = false;
      console.warn('Task data:', error.message);
      event.returnValue = { json: null, error: '无法读取 data.json。为保留原文件，本次启动已暂停保存。' };
    }
  });

  ipcMain.on('widget:post', (event, msg) => {
    if (!isWidget(event) || !msg || typeof msg !== 'object') return;
    switch (msg.action) {
      case 'save':
        if (typeof msg.data !== 'string' || !storeReadable) return;
        try {
          const data = JSON.parse(msg.data);
          if (!Array.isArray(data?.todos)) throw new Error('Invalid task data');
          writeAtomic(storeFile, msg.data);
        } catch (error) {
          console.warn('Task save:', error.message);
          notify('error', '保存失败，请检查本机存储空间及 data.json 的访问权限。');
        }
        break;
      case 'drag': {
        stopPetTravel();
        const [x, y] = widget.getPosition();
        widget.setPosition(x + clamp(msg.dx, -1000, 1000, 0), y + clamp(msg.dy, -1000, 1000, 0));
        break;
      }
      case 'dragEnd': automaticPosition = false; persistPosition(); break;
      case 'petTravel': startPetTravel(msg); break;
      case 'petStop': stopPetTravel(); break;
      case 'resizePet':
      case 'resize':
      case 'size': resize(msg); break;
      case 'copy': if (typeof msg.text === 'string') clipboard.writeText(msg.text); break;
      case 'export': void exportReport(msg); break;
      case 'reminder': schedule(clamp(msg.minutes, 0, 24 * 60, 30)); break;
      case 'snooze':
        clearTimeout(reminderTimer);
        reminderTimer = setTimeout(() => {
          remind();
          schedule(reminderMinutes);
        }, clamp(msg.minutes, 1, 24 * 60, 10) * 60_000);
        break;
      case 'contextMenu':
        Menu.buildFromTemplate([{ label: '退出', click: () => app.quit() }]).popup({ window: widget });
        break;
      case 'quit': app.quit(); break;
    }
  });
}

function startWidget() {
  const icon = nativeImage.createFromPath(iconFile);
  widget = new BrowserWindow({
    ...startBounds(), title, icon, show: false, skipTaskbar: true,
    frame: false, transparent: true, resizable: false, alwaysOnTop: true,
    minimizable: false, maximizable: false, fullscreenable: false,
    webPreferences: {
      preload: path.join(__dirname, 'preload.cjs'),
      nodeIntegration: false, contextIsolation: true, sandbox: true, devTools: !app.isPackaged,
    },
  });
  widget.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  widget.webContents.on('will-frame-navigate', (event) => event.preventDefault());
  widget.once('ready-to-show', () => widget.showInactive());
  widget.on('move', () => {
    if (automaticPosition) return;
    clearTimeout(positionTimer);
    positionTimer = setTimeout(persistPosition, 200);
  });
  widget.on('hide', stopPetTravel);
  widget.on('close', (event) => {
    if (!quitting) {
      event.preventDefault();
      widget.hide();
    }
  });
  screen.on('display-removed', () => {
    stopPetTravel();
    widget.setBounds(fit(widget.getBounds(), screen.getDisplayMatching(widget.getBounds()).workArea));
  });

  const toggle = () => widget.isVisible() ? widget.hide() : widget.show();
  const paw = nativeImage.createFromPath(path.join(path.dirname(webFile), 'assets', 'tray-paw.png'));
  const trayIcon = paw.isEmpty() ? icon.resize({ width: 24, height: 24 }) : paw;
  if (process.platform === 'darwin' && !paw.isEmpty()) trayIcon.setTemplateImage(true);
  tray = new Tray(trayIcon);
  tray.setToolTip(title);
  tray.setContextMenu(Menu.buildFromTemplate([
    { label: '显示 / 隐藏面板', click: toggle },
    { label: '展开面板', click: () => { widget.show(); notify('expand'); } },
    { label: '立即提醒一次', click: remind },
    { label: '回到屏幕右上角', click: () => {
      stopPetTravel();
      automaticPosition = false;
      widget.setBounds(topRight(widget.getBounds()));
      persistPosition();
    } },
    { type: 'separator' },
    { label: '退出 任务喵', click: () => app.quit() },
  ]));
  if (process.platform === 'win32') tray.on('click', toggle);

  return widget.loadFile(webFile);
}

app.setAppUserModelId('local.pettodo.widget');
if (!app.requestSingleInstanceLock()) {
  app.quit();
} else {
  app.on('second-instance', () => widget?.show());
  app.on('before-quit', () => { quitting = true; persistPosition(); });
  app.whenReady().then(() => {
    registerBridge();
    return startWidget();
  }).catch((error) => {
    console.error(error);
    app.exit(1);
  });
}
