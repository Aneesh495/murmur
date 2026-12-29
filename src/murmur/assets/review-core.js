"use strict";
// Pure timeline arithmetic shared by the browser and Node's independent tests.
// Media currentTime is a floating clock, so displayed frames round to nearest.
const MurmurCore = (() => {
  function frameAt(seconds, rate, frames) {
    if (
      !Number.isFinite(seconds) ||
      !Number.isSafeInteger(rate) ||
      rate <= 0 ||
      !Number.isSafeInteger(frames) ||
      frames < 1
    ) {
      throw new RangeError("Invalid media clock");
    }
    return Math.max(0, Math.min(frames - 1, Math.round(seconds * rate)));
  }
  function framePosition(seconds, rate) {
    const position = seconds * rate;
    const nearest = Math.round(position);
    // Only snap the canonical seconds encoding of an integral frame.
    // Genuine fractional positions still round outward when exporting.
    return Number.isSafeInteger(nearest) && nearest / rate === seconds
      ? nearest
      : position;
  }
  function sourceIntervals(plan, startSeconds, endSeconds) {
    if (
      !Number.isFinite(startSeconds) ||
      !Number.isFinite(endSeconds) ||
      startSeconds < 0 ||
      endSeconds <= startSeconds
    ) {
      throw new RangeError("Invalid selection");
    }
    const lo = Math.max(0, Math.floor(framePosition(startSeconds, plan.rate)));
    const hi = Math.min(plan.frames, Math.ceil(framePosition(endSeconds, plan.rate)));
    const intervals = [];
    for (const clip of plan.clips) {
      const start = Math.max(lo, clip.at),
        end = Math.min(hi, clip.at + clip.frames);
      if (start >= end) continue;
      const source = plan.sources.find((s) => s.id === clip.source);
      if (!source) throw new Error("Missing clip source");
      const from = Math.max(
        clip.sourceStart,
        Math.floor(
          clip.sourceStart + ((start - clip.at) * source.rate) / plan.rate,
        ),
      );
      const to = Math.min(
        clip.sourceEnd,
        Math.ceil(
          clip.sourceStart + ((end - clip.at) * source.rate) / plan.rate,
        ),
      );
      if (from < to)
        intervals.push({
          source: source.id,
          rate: source.rate,
          start: from,
          end: to,
        });
    }
    intervals.sort(
      (a, b) => a.source.localeCompare(b.source) || a.start - b.start,
    );
    const merged = [];
    for (const item of intervals) {
      const previous = merged[merged.length - 1];
      if (
        previous &&
        previous.source === item.source &&
        item.start <= previous.end
      )
        previous.end = Math.max(previous.end, item.end);
      else merged.push({ ...item });
    }
    return merged;
  }
  // Read-only source-range preview over the sanitized plan. This does not
  // change the source patch's existing center-interval semantics.
  function selectionFrames(plan, start, end) {
    if (!Number.isFinite(start) || !Number.isFinite(end) || start < 0 || end <= start)
      throw new RangeError("Invalid selection");
    const clamp = n => Math.max(0, Math.min(plan.frames, n));
    return [clamp(Math.floor(framePosition(start, plan.rate))),
            clamp(Math.ceil(framePosition(end, plan.rate)))];
  }
  function rangePreview(plan, start, end) {
    if (!Number.isSafeInteger(start) || !Number.isSafeInteger(end) ||
        start < 0 || end < start || end > plan.frames) throw new RangeError("Invalid output frame range");
    const sources = new Map(plan.sources.map(s => [s.id, s]));
    const hulls = new Map(), contributors = [];
    let rows = 0;
    function emit() {
      if (++rows > 100000) throw new RangeError("Range provenance exceeds row budget");
    }
    function center(clip, frame, source) {
      return BigInt(clip.sourceStart) * BigInt(plan.rate) +
             BigInt(frame - clip.at) * BigInt(source.rate);
    }
    const denominator = BigInt(plan.rate);
    function rational(n, d) {
      let a=n,b=d;
      while (b !== 0n) [a,b] = [b,a%b];
      return d === a ? String(n/a) : String(n/a) + "/" + String(d/a);
    }
    function intersectMasks(source, lo, hi) {
      const masks=source.redactions;
      let a=0,b=masks.length;
      while (a<b) {
        const i=(a+b)>>>1;
        if (masks[i].end<=lo) a=i+1; else b=i;
      }
      const result=[];
      for (let i=a;i<masks.length&&masks[i].start<hi;i++) {
        const m=masks[i];emit();
        result.push({start:Math.max(lo,m.start),end:Math.min(hi,m.end),mode:m.mode});
      }
      return result;
    }
    for (const clip of plan.clips) {
      const lo = Math.max(start, clip.at), hi = Math.min(end, clip.at + clip.frames);
      if (lo >= hi) continue;
      const s = sources.get(clip.source);
      if (!s) throw new Error("Missing clip source");
      const first=center(clip,lo,s), last=center(clip,hi-1,s);
      const support=s.rate===plan.rate ? 0 : 1+Math.ceil(16/(0.94*Math.min(1,plan.rate/s.rate)));
      const left=Math.max(clip.sourceStart,Number(first/denominator)-support);
      const right=Math.min(clip.sourceEnd,Number(last/denominator)+support+1);
      emit();
      if (!hulls.has(s.id)) hulls.set(s.id,[]);
      hulls.get(s.id).push([left,right]);
      contributors.push({clip:clip.id,source:s.id,outputStart:lo,outputEnd:hi,
                         firstPosition:rational(first,denominator),lastPosition:rational(last,denominator),
                         stencilHull:[left,right],overlappingMasks:intersectMasks(s,left,right)});
    }
    const sourceCoverage=[];
    for (const source of plan.sources) {
      const bounds=hulls.get(source.id);
      if (!bounds) continue;
      const deltas=new Map();
      const add=(at,d)=>deltas.set(at,(deltas.get(at)||0)+d);
      for(const [a,b] of bounds){add(a,1);add(b,-1);}
      const ordered=[...deltas.keys()].sort((a,b)=>a-b);
      const segments=[];
      let at=ordered[0],depth=0,distinct=0,measure=0,maximum=0,masked=0;
      for(const stop of ordered){
        if(stop>at){
          const prior=segments.at(-1);
          if(prior&&prior.depth===depth&&prior.end===at) prior.end=stop;
          else {emit();segments.push({start:at,end:stop,depth});}
          if(depth>0){
            distinct+=stop-at;measure+=(stop-at)*depth;maximum=Math.max(maximum,depth);
            // Intersections with disjoint source masks count each native frame once.
            const masks=source.redactions;
            let a=0,b=masks.length;while(a<b){const i=(a+b)>>>1;if(masks[i].end<=at)a=i+1;else b=i;}
            for(let i=a;i<masks.length&&masks[i].start<stop;i++)
              masked+=Math.min(stop,masks[i].end)-Math.max(at,masks[i].start);
          }
        }
        depth+=deltas.get(stop);at=stop;
      }
      emit();
      sourceCoverage.push({source:source.id,distinctFrames:distinct,clipFrameMeasure:measure,
                           maskedDistinctFrames:masked,maxDepth:maximum,segments});
    }
    return {start,end,stage:"pre-effect mix",contributors,sourceCoverage};
  }
  return { frameAt, framePosition, sourceIntervals, selectionFrames, rangePreview };
})();
if (typeof module !== "undefined") module.exports = MurmurCore;
