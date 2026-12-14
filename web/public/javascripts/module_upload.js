/**
 * Uploads one file directly to S3 in three steps:
 * - requests a presigned PUT URL from `/modules/:id/materials/presign`
 * - PUTs the raw bytes directly to S3
 * - confirms completion at `/modules/:id/materials/:material_id/uploaded`
 *
 * Throws an `Error` if presigning or the S3 PUT returns a non-2xx response.
 *
 * @param {object} options Upload parameters.
 * @param {string} options.csrfToken Session CSRF token sent in `X-CSRF-Token`.
 * @param {function(string, object): Promise<Response>} options.fetchFn Fetch implementation.
 * @param {File} options.file Browser `File` object to upload.
 * @param {string} options.moduleId Target learning module id.
 * @return {Promise<object>} Presigned material record from the server.
 */
export async function uploadMaterialFile({ csrfToken, fetchFn, file, moduleId }) {
  const presignResp = await fetchFn(`/modules/${moduleId}/materials/presign`, {
    body: JSON.stringify({
      byte_size: file.size || 0,
      filename: file.name,
      mime_type: file.type || 'application/octet-stream',
    }),
    credentials: 'same-origin',
    headers: {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'X-CSRF-Token': csrfToken,
    },
    method: 'POST',
  });
  const presignData = await presignResp.json();
  if (!presignResp.ok) {
    throw new Error(presignData.error || 'Could not start file upload.');
  }

  const putResp = await fetchFn(presignData.upload_url, {
    body: file,
    headers: { 'Content-Type': file.type || 'application/octet-stream' },
    method: 'PUT',
  });
  if (!putResp.ok) {
    throw new Error(`Upload failed for ${file.name}.`);
  }

  const materialId = presignData.material.material_id;
  await fetchFn(`/modules/${moduleId}/materials/${materialId}/uploaded`, {
    credentials: 'same-origin',
    headers: { 'Accept': 'application/json', 'X-CSRF-Token': csrfToken },
    method: 'POST',
  });
  return presignData.material;
}

/**
 * Polls `pollContainer.dataset.statusUrl` until `stage` leaves `'ingesting'`,
 * then invokes `navigate(redirect_url)`.
 *
 * @param {Element} pollContainer Element carrying `data-status-url`.
 * @param {object=} options Dependency overrides for tests.
 * @param {function(string, object): Promise<Response>=} options.fetchFn Fetch implementation.
 * @param {function(string): void=} options.navigate Navigation callback; defaults to
 *   `window.location.assign`.
 * @param {number=} options.delayMs Milliseconds between polls; defaults to `2000`.
 * @return {Promise<void>} Resolves once navigation is triggered.
 */
export async function pollIngestionStatus(pollContainer, options = {}) {
  const statusUrl = pollContainer.dataset.statusUrl;
  const fetchFn = options.fetchFn || window.fetch.bind(window);
  const navigate = options.navigate || ((url) => {
    window.location.assign(url);
  });
  const delayMs = options.delayMs ?? 2000;

  const statusEl = pollContainer.querySelector ?
    pollContainer.querySelector('#ingest-poll-status') : null;

  while (true) {
    const resp = await fetchFn(statusUrl, {
      credentials: 'same-origin',
      headers: { 'Accept': 'application/json' },
    });
    const data = await resp.json();
    if (data.stage !== 'ingesting') {
      navigate(data.redirect_url);
      return;
    }
    if (statusEl && data.progress_label) {
      statusEl.textContent = data.progress_label;
    }
    await new Promise((resolve) => setTimeout(resolve, delayMs));
  }
}

/**
 * Binds `#material-upload-form` submission and `[data-ingesting-poll]` status
 * polling when present in the DOM.
 *
 * @return {void}
 */
function bootModuleUpload() {
  const form = document.getElementById('material-upload-form');
  if (form) {
    form.addEventListener('submit', async (event) => {
      event.preventDefault();
      const input = document.getElementById('material-file-input');
      const statusEl = document.getElementById('upload-status');
      const files = Array.from(input.files || []);
      if (files.length === 0) {
        return;
      }

      statusEl.textContent = 'Uploading…';
      try {
        for (const file of files) {
          await uploadMaterialFile({
            csrfToken: form.dataset.csrf,
            fetchFn: window.fetch.bind(window),
            file,
            moduleId: form.dataset.moduleId,
          });
        }
        window.location.reload();
      } catch (err) {
        statusEl.textContent = err.message;
      }
    });
  }

  const pollEl = document.querySelector('[data-ingesting-poll]');
  if (pollEl) {
    pollIngestionStatus(pollEl);
  }
}

if (typeof document !== 'undefined') {
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', bootModuleUpload);
  } else {
    bootModuleUpload();
  }
}
