<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="512" height="512" viewBox="0 0 512 512">
  <title>Helium</title>
  <defs>
    <linearGradient id="main" x1="0" y1="0" x2="1" y2="1">
      <stop stop-color="{{ icon_main }}"/>
      <stop offset="1" stop-color="{{ icon_main_end }}"/>
    </linearGradient>
    <path id="star" d="M256 44 297 74 278 218 394 130 441 150 435 201 300 256 435 311 441 362 394 382 278 294 297 438 256 468 215 438 234 294 118 382 71 362 77 311 212 256 77 201 71 150 118 130 234 218 215 74Z"/>
  </defs>
  <use xlink:href="#star" y="12" fill="{{ icon_shadow }}"/>
  <use xlink:href="#star" fill="url(#main)"/>
  <path d="M256 44 297 74 278 218 256 256 234 218 215 74Z" fill="{{ icon_mark }}"/>
</svg>
