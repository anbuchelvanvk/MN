// MN Family - Drive upload (Google Apps Script web app).
//
// Saves the photos the app's server sends into a Drive folder (Instant Sale
// bills and products; Purchase Department parcels), and opens Drive uploads
// for big files (a parcel's unboxing video) that the phone sends itself.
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
    // A big file (a parcel's unboxing video): open a Drive upload for this one
    // file; the phone sends the video straight to it.
    if (req.action === 'session') return reply(openUpload(req));
    // A file the phone uploaded (KONAR Book PDF, media draft): anyone with
    // the link can view it, so the app can open it. Only files in the
    // folder named in the request.
    if (req.action === 'share') return reply(shareFile(req, folder));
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

function openUpload(req) {
  var res = UrlFetchApp.fetch(
    'https://www.googleapis.com/upload/drive/v3/files?uploadType=resumable&supportsAllDrives=true&fields=id,name',
    {
      method: 'post',
      contentType: 'application/json; charset=UTF-8',
      headers: {
        Authorization: 'Bearer ' + ScriptApp.getOAuthToken(),
        'X-Upload-Content-Type': String(req.mime || 'video/mp4'),
        'X-Upload-Content-Length': String(req.size),
      },
      payload: JSON.stringify({ name: String(req.name), parents: [String(req.folderId)], description: String(req.key || '') }),
      muteHttpExceptions: true,
    }
  );
  var h = res.getHeaders();
  var url = h.Location || h.location;
  if (!url) return { ok: false, error: 'Drive said ' + res.getResponseCode() + ': ' + res.getContentText().slice(0, 150) };
  return { ok: true, uploadUrl: url };
}

function shareFile(req, folder) {
  var file = DriveApp.getFileById(String(req.fileId));
  // Only the uploader's own file: the server sends their tag ("media/65/"),
  // which it also wrote into the file's description when the upload opened.
  var owner = String(req.owner || '');
  if (!owner || file.getDescription().indexOf(owner) !== 0) return { ok: false, error: 'not your upload' };
  var parents = file.getParents();
  while (parents.hasNext()) {
    if (parents.next().getId() === folder.getId()) {
      file.setSharing(DriveApp.Access.ANYONE_WITH_LINK, DriveApp.Permission.VIEW);
      return { ok: true, id: file.getId(), url: file.getUrl() };
    }
  }
  return { ok: false, error: 'not in this folder' };
}

function reply(o) {
  return ContentService.createTextOutput(JSON.stringify(o)).setMimeType(ContentService.MimeType.JSON);
}
