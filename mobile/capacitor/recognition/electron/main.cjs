"use strict";

const { app, BrowserWindow, ipcMain, session } = require("electron");
const path = require("path");
const { DesktopSdk } = require("./sdk.cjs");

const root = path.resolve(__dirname, "..");
let sdk;

function pagePath() {
  const www = path.join(root, "www", "index.html");
  return www;
}

function createWindow() {
  const win = new BrowserWindow({
    width: 1280,
    height: 840,
    backgroundColor: "#F3F6FC",
    webPreferences: {
      preload: path.join(__dirname, "preload.cjs"),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: false,
    },
  });
  win.loadFile(pagePath());
  return win;
}

app.whenReady().then(() => {
  session.defaultSession.setPermissionRequestHandler((_contents, permission, callback) => {
    callback(permission === "media" || permission === "mediaKeySystem");
  });
  sdk = new DesktopSdk(root);
  ipcMain.handle("identixia", async (_event, method, args) => {
    try {
      return { value: await Promise.resolve(sdk.call(method, args || {})) };
    } catch (error) {
      throw new Error(error && error.message ? error.message : String(error));
    }
  });
  createWindow();
});

app.on("window-all-closed", () => app.quit());
