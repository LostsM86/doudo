const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('desktopBridge', {
  load: () => ipcRenderer.sendSync('widget:load'),
  post: (message) => ipcRenderer.send('widget:post', message),
  onEvent: (callback) => {
    ipcRenderer.on('widget:event', (_event, name, detail) => callback(name, detail));
  },
});
