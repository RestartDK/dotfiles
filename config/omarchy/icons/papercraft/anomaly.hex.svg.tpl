<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="512" height="512" viewBox="0 0 512 512">
  <title>Hex</title>
  <defs>
    <linearGradient id="main" x1="0" y1="0" x2="1" y2="1">
      <stop stop-color="{{ icon_main }}"/>
      <stop offset="1" stop-color="{{ icon_main_end }}"/>
    </linearGradient>
    <path id="rings" fill="none" stroke-width="34" stroke-linejoin="round"
          d="M256 60 426 158V354L256 452 86 354V158Z M256 136 360 196V316L256 376 152 316V196Z"/>
    <path id="core" d="M256 198 306 227V285L256 314 206 285V227Z"/>
  </defs>
  <use xlink:href="#rings" y="12" stroke="{{ icon_shadow }}"/>
  <use xlink:href="#rings" stroke="url(#main)"/>
  <use xlink:href="#core" y="12" fill="{{ icon_shadow }}"/>
  <use xlink:href="#core" fill="{{ icon_mark }}"/>
</svg>
