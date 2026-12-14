/**
 * Uploads a single File directly to S3 via presigned PUT and confirms completion.
 * @param {object} options Upload parameters.
 * @param {string} options.csrfToken Session CSRF token.
 * @param {function(string, object): Promise<Response>} options.fetchFn Fetch implementation.
 * @param {File} options.file Browser File object.
 * @param {string} options.moduleId Module identifier.
 * @return {Promise<object>} Confirmed material record.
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
 * Polls GET /modules/:id/status until ingestion leaves the ingesting stage.
 * @param {Element} pollContainer Container with data-status-url.
 * @param {object=} options Optional dependencies for testing.
 * @return {Promise<void>} Resolves when polling stops.
 */
export async function pollIngestionStatus(pollContainer, options = {}) {
  const statusUrl = pollContainer.dataset.statusUrl;
  const fetchFn = options.fetchFn || window.fetch.bind(window);
  const navigate = options.navigate || ((url) => {
    window.location.assign(url);
  });
  const delayMs = options.delayMs ?? 2000;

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
    await new Promise((resolve) => setTimeout(resolve, delayMs));
  }
}

/**
 * Attaches upload handlers and ingestion polling on DOMContentLoaded.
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
