"use strict";

const { contextBridge, ipcRenderer } = require("electron");

const plugin = {
  setup: (args) => ipcRenderer.invoke("identixia", "setup", args || {}),
  activate: (args) => ipcRenderer.invoke("identixia", "activate", args || {}),
  open: (args) => ipcRenderer.invoke("identixia", "open", args || {}),
  execute: (args) => ipcRenderer.invoke("identixia", "execute", args || {}),
};

contextBridge.exposeInMainWorld("Capacitor", {
  registerPlugin: () => plugin,
  Plugins: { IdentixiaFaceSDK: plugin },
});
