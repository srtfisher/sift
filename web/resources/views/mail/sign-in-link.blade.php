<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="color-scheme" content="light">
  <meta name="supported-color-schemes" content="light">
  <title>Sign in to Sift</title>
  <style>
    :root { color-scheme: light; }
    .button:hover { background: #14213a !important; }
    @media (max-width: 480px) {
      .page { padding: 28px 14px !important; }
      .paper { padding: 32px 24px !important; }
      .button { display: block !important; }
    }
  </style>
</head>
<body style="margin:0; padding:0; background:#cfe4ec;">
  <div style="display:none; max-height:0; overflow:hidden;">This link works once and expires in {{ $minutes }} minutes.</div>
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" bgcolor="#cfe4ec" style="background:#cfe4ec;">
    <tr>
      <td class="page" align="center" style="padding:48px 20px;">
        <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="max-width:500px; font-family:'Bricolage Grotesque',system-ui,-apple-system,'Segoe UI',Helvetica,Arial,sans-serif; color:#14213a;">
          <tr>
            <td align="left" style="padding:0 6px 22px;">
              <img src="{{ $message->embed(resource_path('images/mail-logo.png')) }}" width="100" alt="Sift" style="display:block; width:100px; height:auto; border:0; font-size:28px; font-weight:800; color:#c93321;">
            </td>
            <td align="right" valign="top" style="padding:0 6px 22px; font-size:0; line-height:0; white-space:nowrap;" aria-hidden="true">
              <span style="display:inline-block; width:50px; height:20px; margin:8px 10px 0 0; border-radius:20px; background:#ffffff; transform:rotate(-14deg); vertical-align:top;"></span>
              <span style="display:inline-block; width:16px; height:16px; margin:30px 6px 0 0; border-radius:50%; background:#c93321; vertical-align:top;"></span>
              <span style="display:inline-block; width:34px; height:34px; border-radius:50%; background:#ffd35c; vertical-align:top;"></span>
              <span style="display:inline-block; width:20px; height:20px; margin:26px 0 0 2px; border-radius:50%; background:#14213a; vertical-align:top;"></span>
            </td>
          </tr>
          <tr>
            <td class="paper" colspan="2" align="left" bgcolor="#ffffff" style="padding:40px; border-radius:26px; background:#ffffff;">
              <h1 style="margin:0 0 12px; font-size:32px; line-height:1.12; font-weight:800; letter-spacing:-.03em;">Sign in to Sift</h1>
              <p style="margin:0 0 26px; font-size:17px; line-height:1.5;">This link works once and expires in {{ $minutes }} minutes.</p>
              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
                <tr>
                  <td align="left">
                    <a class="button" href="{{ $url }}" style="display:inline-block; padding:14px 30px; border-radius:30px; background:#c93321; color:#ffffff; font-size:17px; line-height:1.3; font-weight:700; text-align:center; text-decoration:none;">Sign in</a>
                  </td>
                </tr>
              </table>
              <p style="margin:28px 0 6px; font-size:14px; line-height:1.5; color:#53677b;">Button not working? Paste this into your browser:</p>
              <p style="margin:0; font-size:13px; line-height:1.5; word-break:break-all;"><a href="{{ $url }}" style="color:#53677b;">{{ $url }}</a></p>
            </td>
          </tr>
          <tr>
            <td colspan="2" align="left" style="padding:22px 6px 0; font-size:14px; line-height:1.5; color:#3d5267;">If you didn’t ask for this, you can ignore this email.</td>
          </tr>
        </table>
      </td>
    </tr>
  </table>
</body>
</html>
