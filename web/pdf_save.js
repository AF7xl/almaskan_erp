// The picker must be opened directly from the Save button's user gesture.
window.erpCanChoosePdfDestination = () => window.isSecureContext && typeof window.showSaveFilePicker === 'function';
window.erpSavePdf = async (name, bytes, extension = 'pdf', mime = 'application/pdf') => {
  if (window.erpCanChoosePdfDestination()) {
    let handle;
    try {
      handle = await window.showSaveFilePicker({
        suggestedName: name,
        id: 'erp-' + extension + '-export',
        types: [{description: extension.toUpperCase() + ' file', accept: {[mime]: ['.' + extension]}}],
        excludeAcceptAllOption: true
      });
    } catch (error) {
      if (error.name === 'AbortError') return null;
      throw error;
    }
    const writer = await handle.createWritable();
    try {
      await writer.write(bytes);
      await writer.close();
    } catch (error) {
      try { await writer.abort(); } catch (_) {}
      throw error;
    }
    return handle.name;
  }
  return window.erpDownloadFile(name, bytes, mime);
};
// Separate explicit user action when a browser picker is unavailable or blocked.
window.erpDownloadFile = (name, bytes, mime) => {
  const blob = new Blob([bytes], {type: mime});
  const url = URL.createObjectURL(blob);
  const anchor = document.createElement('a');
  anchor.href = url;
  anchor.download = name;
  document.body.appendChild(anchor);
  anchor.click();
  anchor.remove();
  setTimeout(() => URL.revokeObjectURL(url), 60000);
  return name;
};
