/* One reusable OCR worker. Factory owns bundled assets; pool owns lifecycle. */
(function(root) {
  'use strict';
  class WorkerPool {
    constructor({create,timeoutMs=60000}) {
      this.create=create;this.timeoutMs=timeoutMs;this.entry=null;this.operation=null;
    }
    createEntry() {
      const entry={worker:null,dispose:()=>{},cancel:new AbortController()};
      this.entry=entry;
      try {
        const created=this.create(()=>this.entry===entry);
        entry.dispose=created.dispose;
        entry.ready=Promise.resolve(created.ready).then(async worker=>{
          if(this.entry!==entry) {await worker.terminate();throw Error('Reading cancelled.');}
          entry.worker=worker;return worker;
        });
        // A cancelled caller may have left before an asynchronous factory fails.
        entry.ready.catch(()=>{});
        return entry;
      } catch(error) {
        this.entry=null;entry.dispose();throw error;
      }
    }
    async wait(promise,entry,signal) {
      const signals=[entry.cancel.signal,signal].filter(Boolean);
      let timer,rejectCancelled;
      const cancelled=new Promise((_,reject)=>{rejectCancelled=()=>reject(Error('Reading cancelled.'));});
      for(const s of signals) {
        s.addEventListener('abort',rejectCancelled,{once:true});
        if(s.aborted)rejectCancelled();
      }
      try {
        return await Promise.race([promise,cancelled,new Promise((_,reject)=>{
          timer=setTimeout(()=>reject(Error('Reading timed out. Try a smaller, clearer screenshot.')),this.timeoutMs);
        })]);
      } finally {
        clearTimeout(timer);
        for(const s of signals)s.removeEventListener('abort',rejectCancelled);
      }
    }
    async recognize(image,{signal}={}) {
      if(this.operation)throw Error('Wait for the current screenshot to finish.');
      if(signal?.aborted)throw Error('Reading cancelled.');
      const ticket={};this.operation=ticket;
      let entry;
      try {
        entry=this.entry||this.createEntry();
        const worker=await this.wait(entry.ready,entry,signal);
        return await this.wait(worker.recognize(image,{}, {text:true,blocks:true}),entry,signal);
      } catch(error) {
        if(entry && this.entry===entry)await this.stop();
        throw error;
      } finally { if(this.operation===ticket)this.operation=null; }
    }
    async stop() {
      const entry=this.entry;this.entry=null;
      if(!entry)return;
      entry.cancel.abort();entry.dispose();
      if(entry.worker)await entry.worker.terminate();
    }
  }
  root.LightenOCR={WorkerPool};
})(globalThis);
