export class ThemeManager {
  constructor() {
    this.listeners = new Set();
  }

  getMode() {
    return document.documentElement.dataset.mode;
  }

  toggle() {
    const nextMode = this.getMode() === 'dark' ? 'light' : 'dark';
    document.documentElement.dataset.mode = nextMode;
    localStorage.lugMode = nextMode;
    for (const listener of this.listeners) {
      listener(nextMode);
    }
  }

  subscribe(listener) {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  }

  bindToggleButton(buttonElement) {
    if (!buttonElement) return;
    buttonElement.onclick = () => this.toggle();
  }
}
