// MN Family - Instant Sale photo upload (Google Apps Script web app).
//
// Saves the photos the app's server sends into the Instant Sale Drive folder,
// named "<Bill No>_Bill.jpg" / "<Bill No>_ProductImage.jpg".
// Do not paste this file: run `node tools/setup_drive.mjs ...` and paste
// tools/drive_upload_ready.gs (the same code with the secret filled in).
// Deploy: Deploy > New deployment > Web app, Execute as: Me,
// Who has access: Anyone. Copy the Web app URL.
var SECRET = '__SECRET__';

function doPost(e) {
  try {
    var req = JSON.parse(e.postData.contents);
    if (!req || req.secret !== SECRET || SECRET.indexOf('__') === 0) return reply({ ok: false, error: 'not allowed' });
    var folder = DriveApp.getFolderById(req.folderId);
    if (req.ping) return reply({ ok: true, folder: folder.getName() });
    // Sent before (a retry): the same file.
    var name = String(req.name);
    var key = String(req.key || '');
    var same = folder.getFilesByName(name);
    var taken = false;
    while (same.hasNext()) {
      var f = same.next();
      if (f.getDescription() === key) return reply({ ok: true, id: f.getId(), url: f.getUrl(), name: f.getName() });
      taken = true;
    }
    // Another sale with the same bill number (another brand).
    if (taken && req.altName) {
      name = String(req.altName);
      var alt = folder.getFilesByName(name);
      while (alt.hasNext()) {
        var g = alt.next();
        if (g.getDescription() === key) return reply({ ok: true, id: g.getId(), url: g.getUrl(), name: g.getName() });
      }
    }
    var blob = Utilities.newBlob(Utilities.base64Decode(req.data), req.mime || 'image/jpeg', name);
    var file = folder.createFile(blob);
    file.setDescription(key);
    return reply({ ok: true, id: file.getId(), url: file.getUrl(), name: file.getName() });
  } catch (err) {
    return reply({ ok: false, error: String(err).slice(0, 200) });
  }
}

function reply(o) {
  return ContentService.createTextOutput(JSON.stringify(o)).setMimeType(ContentService.MimeType.JSON);
}
