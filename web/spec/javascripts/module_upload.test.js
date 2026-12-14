import assert from 'node:assert/strict';
import test from 'node:test';
import { pollIngestionStatus, uploadMaterialFile } from '../../public/javascripts/module_upload.js';

test('uploadMaterialFile presigns, PUTs file to S3, and marks uploaded', async () => {
  const calls = [];
  const fetchFn = async (url, init) => {
    calls.push({ method: init.method, url });
    if (url.endsWith('/presign')) {
      return {
        json: async () => ({
          material: { material_id: 'mat_1' },
          upload_url: 'https://s3.test/put-here',
        }),
        ok: true,
      };
    }
    return { json: async () => ({ ok: true }), ok: true };
  };

  const material = await uploadMaterialFile({
    csrfToken: 'tok',
    fetchFn,
    file: { name: 'guide.md', size: 120, type: 'text/markdown' },
    moduleId: 'mod_1',
  });

  assert.equal(material.material_id, 'mat_1');
  assert.deepEqual(calls, [
    { method: 'POST', url: '/modules/mod_1/materials/presign' },
    { method: 'PUT', url: 'https://s3.test/put-here' },
    { method: 'POST', url: '/modules/mod_1/materials/mat_1/uploaded' },
  ]);
});

test('pollIngestionStatus navigates once stage leaves ingesting', async () => {
  let count = 0;
  let navigatedTo = null;
  const pollEl = { dataset: { statusUrl: '/modules/mod_1/status' }};

  await pollIngestionStatus(pollEl, {
    delayMs: 1,
    fetchFn: async () => {
      count += 1;
      const stage = count < 2 ? 'ingesting' : 'reviewing_map';
      return { json: async () => ({ redirect_url: '/modules/mod_1/map', stage }) };
    },
    navigate: (url) => {
      navigatedTo = url;
    },
  });

  assert.equal(count, 2);
  assert.equal(navigatedTo, '/modules/mod_1/map');
});

test('pollIngestionStatus updates #ingest-poll-status with progress_label', async () => {
  let count = 0;
  const statusEl = { textContent: '' };
  const pollEl = {
    dataset: { statusUrl: '/modules/mod_1/status' },
    querySelector: (selector) => (selector === '#ingest-poll-status' ? statusEl : null),
  };

  await pollIngestionStatus(pollEl, {
    delayMs: 1,
    fetchFn: async () => {
      count += 1;
      if (count === 1) {
        return {
          json: async () => ({
            progress_label: 'Reading deck.pptx (3 of 10 pages ready)…',
            stage: 'ingesting',
          }),
        };
      }
      return { json: async () => ({ redirect_url: '/modules/mod_1/map', stage: 'reviewing_map' }) };
    },
    navigate: () => {},
  });

  assert.equal(statusEl.textContent, 'Reading deck.pptx (3 of 10 pages ready)…');
});
