// The picker must be opened directly from the Save button's user gesture.
window.erpCanChoosePdfDestination = () => window.isSecureContext && typeof window.showSaveFilePicker === 'function';
window.erpSavePdf = async (name, bytes) => {
  if (window.erpCanChoosePdfDestination()) {
    let handle;
    try {
      handle = await window.showSaveFilePicker({
        suggestedName: name,
        id: 'erp-pdf-export',
        types: [{description: 'PDF document', accept: {'application/pdf': ['.pdf']}}],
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
  const blob = new Blob([bytes], {type: 'application/pdf'});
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
