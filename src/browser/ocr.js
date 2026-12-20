/* One reusable OCR worker. The factory owns bundled assets, the pool owns its lifecycle. */
(function (root) {
  'use strict';

  class WorkerPool {
    constructor({ create, timeoutMs = 60000 }) {
      this.create = create;
      this.timeoutMs = timeoutMs;
      this.entry = null;
      this.operation = null;
    }

    createEntry() {
      const entry = { worker: null, dispose: () => {}, cancel: new AbortController() };
      this.entry = entry;
      try {
        const created = this.create(() => this.entry === entry);
        entry.dispose = created.dispose;
        entry.ready = Promise.resolve(created.ready).then(async worker => {
          if (this.entry !== entry) {
            await worker.terminate();
            throw Error('Reading cancelled.');
          }
          entry.worker = worker;
          return worker;
        });
        // A cancelled caller may have left before an asynchronous factory fails.
        entry.ready.catch(() => {});
        return entry;
      } catch (error) {
        this.entry = null;
        entry.dispose();
        throw error;
      }
    }

    async wait(promise, entry, signal) {
      const signals = [entry.cancel.signal, signal].filter(Boolean);
      let timer, rejectCancelled;
      const cancelled = new Promise((_, reject) => {
        rejectCancelled = () => reject(Error('Reading cancelled.'));
      });
      for (const source of signals) {
        source.addEventListener('abort', rejectCancelled, { once: true });
        if (source.aborted) rejectCancelled();
      }
      const timeout = new Promise((_, reject) => {
        timer = setTimeout(() => reject(Error('Reading timed out. Try a smaller, clearer screenshot.')), this.timeoutMs);
      });
      try {
        return await Promise.race([promise, cancelled, timeout]);
      } finally {
        clearTimeout(timer);
        for (const source of signals) source.removeEventListener('abort', rejectCancelled);
      }
    }

    async recognize(image, { signal } = {}) {
      if (this.operation) throw Error('Wait for the current screenshot to finish.');
      if (signal?.aborted) throw Error('Reading cancelled.');
      const ticket = {};
      this.operation = ticket;
      let entry;
      try {
        entry = this.entry || this.createEntry();
        const worker = await this.wait(entry.ready, entry, signal);
        if (this.entry !== entry || signal?.aborted) throw Error('Reading cancelled.');
        const result = worker.recognize(image, {}, { text: true, blocks: true });
        return await this.wait(result, entry, signal);
      } catch (error) {
        if (entry && this.entry === entry) await this.stop();
        throw error;
      } finally {
        if (this.operation === ticket) this.operation = null;
      }
    }

    async stop() {
      const entry = this.entry;
      this.entry = null;
      if (!entry) return;
      entry.cancel.abort();
      entry.dispose();
      if (entry.worker) await entry.worker.terminate();
    }
  }

  root.LightenOCR = { WorkerPool };
})(globalThis);
