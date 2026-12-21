/* Browser file I/O only. Odin validates archive ranges, shape and source integrity. */
(function (root) {
  'use strict';
  const encoder = new TextEncoder(), decoder = new TextDecoder('utf-8', { fatal: true });
  const digest = async bytes => [...new Uint8Array(await crypto.subtle.digest('SHA-256', bytes))].map(n => n.toString(16).padStart(2, '0')).join('');
  class SourceFile {
    constructor({ handle = null, file = null, caseId, limits, invoke }) {
      Object.assign(this, { handle, file, caseId, limits, invoke });
      this.entries = new Map(); this.writer = null; this.position = 0;
      this.bufferedBytes = 0; this.committedBytes = 0; this.expectedModified = null;
      this.error = null; this.closed = false;
    }
    get readOnly() { return !this.handle; }
    ensureOpen() {
      if (this.closed) throw Error('The evidence file was closed.');
    }
    async currentFile() {
      this.ensureOpen();
      const file = this.handle ? await this.handle.getFile() : this.file;
      this.ensureOpen();
      return file;
    }
    async start() {
      if (this.closed || this.readOnly || this.error) throw Error('Choose a writable evidence file before collecting more views.');
      if (this.writer) return;
      const file = await this.currentFile();
      if (this.expectedModified !== null && (file.size !== this.committedBytes || file.lastModified !== this.expectedModified))
        throw Error('The evidence file changed outside Lighten. Save to another file or reopen an intact file.');
      if (this.expectedModified === null) {
        if (file.size !== 0) throw Error('The selected output file is no longer empty. Choose another file.');
        this.expectedModified = file.lastModified;
      }
      const writer = await this.handle.createWritable({ keepExistingData: this.position !== 0 });
      // Closure can finish while the browser is still granting the writer.
      if (this.closed) {
        await writer.abort();
        throw Error('The evidence file was closed.');
      }
      this.writer = writer;
      if (this.position) await writer.seek(this.position);
    }
    async write(bytes) {
      if (this.position + bytes.length > this.limits.fileBytes) throw Error('The local evidence file reached its size limit. Save your work before continuing.');
      await this.start();
      this.ensureOpen();
      await this.writer.write(bytes);
      this.ensureOpen();
      this.position += bytes.length;
    }
    async initialize() {
      await this.write(encoder.encode(JSON.stringify({ schema: 'lighten-evidence/1', caseId: this.caseId }) + '\n'));
    }
    async fail(error) {
      this.error = error;
      const writer = this.writer; this.writer = null;
      if (writer) try { await writer.abort(); } catch { /* Retain pending sources in RAM for recovery. */ }
      this.position = this.committedBytes;
    }
    async flush() {
      if (!this.writer) return;
      try {
        const preceding = await this.currentFile();
        this.ensureOpen();
        if (preceding.size !== this.committedBytes || preceding.lastModified !== this.expectedModified)
          throw Error('The evidence file changed during collection. Save to another file before continuing.');
        const writer = this.writer; await writer.close(); this.writer = null;
        const file = await this.currentFile();
        if (file.size !== this.position) throw Error('Evidence file size does not match the completed write.');
        this.committedBytes = file.size; this.expectedModified = file.lastModified;
        this.bufferedBytes = 0;
        for (const entry of this.entries.values()) entry.image = null;
      } catch (error) { await this.fail(error); throw error; }
    }
    async put(info, image, metadata) {
      if (this.readOnly || this.closed || this.error) throw Error('Choose a writable evidence file before collecting more views.');
      if (this.entries.has(info.id)) return this.entries.get(info.id);
      try {
        if (this.bufferedBytes && this.bufferedBytes + info.bytes > this.limits.bufferBytes) {
          if (metadata) await this.checkpoint(typeof metadata === 'function' ? metadata() : metadata); else await this.flush();
        }
        const entry = { ...info, offset: this.position, image };
        await this.write(encoder.encode(image));
        this.entries.set(info.id, entry); this.bufferedBytes += info.bytes;
        if (this.bufferedBytes > this.limits.bufferBytes) {
          if (metadata) await this.checkpoint(typeof metadata === 'function' ? metadata() : metadata); else await this.flush();
        }
        return entry;
      } catch (error) { await this.fail(error); throw error; }
    }
    async checkpoint(metadata) {
      this.ensureOpen();
      if (metadata.id !== this.caseId) throw Error('Evidence file belongs to another case.');
      const used = new Set(metadata.captures.map(c => c.image));
      const sources = [...used].map(id => {
        const entry = this.entries.get(id);
        if (!entry) throw Error('A source is missing from this evidence file.');
        return { id: entry.sha256, offset: entry.offset, bytes: entry.bytes };
      }).sort((a, b) => a.offset - b.offset);
      const record = { ...metadata, captures: metadata.captures.map(c => ({ ...c, image: this.entries.get(c.image).sha256 })) };
      const bytes = encoder.encode(JSON.stringify({ schema: 'lighten-evidence/1', caseId: this.caseId, record, sources }));
      if (bytes.length > this.limits.manifestBytes) throw Error('Evidence metadata reached its size limit.');
      const offset = this.position, hash = await digest(bytes);
      const footer = encoder.encode('\n' + JSON.stringify({ lightenCheckpoint: 1, offset, bytes: bytes.length, sha256: hash }) + '\n');
      if (offset + bytes.length + footer.length > this.limits.fileBytes) throw Error('Evidence file reached its size limit.');
      try { await this.write(bytes); await this.write(footer); await this.flush(); }
      catch (error) { await this.fail(error); throw error; }
    }
    async url(id) {
      this.ensureOpen();
      const entry = this.entries.get(id);
      if (!entry) throw Error('Source image is unavailable.');
      if (entry.image) return entry.image;
      const file = await this.currentFile();
      if (!file || file.size < entry.offset + entry.bytes) throw Error('The source image is missing from the evidence file.');
      const image = decoder.decode(await file.slice(entry.offset, entry.offset + entry.bytes).arrayBuffer());
      this.ensureOpen();
      this.invoke('validateSource', { id, image });
      return image;
    }
    async abort() {
      this.closed = true;
      const writer = this.writer; this.writer = null;
      if (writer) try { await writer.abort(); } catch { /* File remains at the preceding committed checkpoint. */ }
      this.entries.clear(); this.bufferedBytes = 0;
    }
    static async inspect(file, invoke, limits) {
      if (file.size > limits.fileBytes || file.size < 2) throw Error('Invalid evidence file size.');
      const headerBytes = new Uint8Array(await file.slice(0, 1024).arrayBuffer());
      const newline = headerBytes.indexOf(10);
      if (newline < 0) throw Error('Evidence file header is missing.');
      const header = decoder.decode(headerBytes.subarray(0, newline));
      const tailStart = Math.max(0, file.size - 512);
      const tail = new Uint8Array(await file.slice(tailStart).arrayBuffer());
      if (tail.at(-1) !== 10) throw Error('Evidence file has no completed checkpoint.');
      const start = tail.lastIndexOf(10, tail.length - 2) + 1;
      const footerOffset = tailStart + start;
      const content = decoder.decode(tail.subarray(start, tail.length - 1));
      const footer = invoke('archiveFooter', { content, fileBytes: file.size, footerOffset });
      const manifest = decoder.decode(await file.slice(footer.offset, footer.offset + footer.bytes).arrayBuffer());
      return invoke('archiveManifest', { content: manifest, sha256: footer.sha256, header, offset: footer.offset });
    }
  }
  root.LightenSources = { SourceFile };
})(globalThis);
