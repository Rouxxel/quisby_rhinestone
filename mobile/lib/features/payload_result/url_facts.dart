/// Offline URL facts: neutral, deterministic observations extracted from the
/// link itself — hosting platform, region hints, institution endings, country
/// endings, direct downloads, tracking parameters.
///
/// These are deliberately separate from the risk warnings in
/// `url_heuristics.dart`: a fact is neutral context ("hosted on a free Vercel
/// deployment"), never a verdict. Inferences are phrased as inferences.
library;

/// A neutral observation about a link, extracted offline from the URL alone.
class UrlFact {
  const new(this.message);

  final String message;
}

/// Hosting platforms whose subdomains are free or near-free deployments.
/// Anyone can publish there in minutes, so the platform name says nothing
/// about who operates the site.
const Map<String, String> freeHostingPlatforms = {
  'vercel.app': 'Vercel',
  'netlify.app': 'Netlify',
  'github.io': 'GitHub Pages',
  'gitlab.io': 'GitLab Pages',
  'pages.dev': 'Cloudflare Pages',
  'workers.dev': 'Cloudflare Workers',
  'firebaseapp.com': 'Firebase',
  'web.app': 'Firebase',
  'herokuapp.com': 'Heroku',
  'azurewebsites.net': 'Azure App Service',
  'blogspot.com': 'Blogger',
  'wordpress.com': 'WordPress.com',
  'weebly.com': 'Weebly',
  'wixsite.com': 'Wix',
  'glitch.me': 'Glitch',
  'repl.co': 'Replit',
  'replit.app': 'Replit',
  'pythonanywhere.com': 'PythonAnywhere',
  'surge.sh': 'Surge',
  'neocities.org': 'Neocities',
  'weeblysite.com': 'Weebly',
  'square.site': 'Square',
  'shopify.com': 'Shopify',
  'myshopify.com': 'Shopify',
}; // fmt: skip

/// Temporary tunnel services: the address is ephemeral by design.
const Map<String, String> tunnelServices = {
  'ngrok.io': 'ngrok',
  'ngrok-free.app': 'ngrok',
  'ngrokfree.app': 'ngrok',
  'trycloudflare.com': 'Cloudflare Tunnel',
  'loca.lt': 'localtunnel',
  'serveo.net': 'Serveo',
  'zrok.io': 'zrok',
  'bore.pub': 'bore',
}; // fmt: skip

/// AWS region codes and their publicly documented locations.
const Map<String, String> awsRegions = {
  'us-east-1': 'N. Virginia, USA',
  'us-east-2': 'Ohio, USA',
  'us-west-1': 'N. California, USA',
  'us-west-2': 'Oregon, USA',
  'af-south-1': 'Cape Town, South Africa',
  'ap-east-1': 'Hong Kong',
  'ap-south-1': 'Mumbai, India',
  'ap-south-2': 'Hyderabad, India',
  'ap-southeast-1': 'Singapore',
  'ap-southeast-2': 'Sydney, Australia',
  'ap-southeast-3': 'Jakarta, Indonesia',
  'ap-southeast-4': 'Melbourne, Australia',
  'ap-northeast-1': 'Tokyo, Japan',
  'ap-northeast-2': 'Seoul, South Korea',
  'ap-northeast-3': 'Osaka, Japan',
  'ca-central-1': 'Canada (Central)',
  'ca-west-1': 'Calgary, Canada',
  'eu-central-1': 'Frankfurt, Germany',
  'eu-central-2': 'Zurich, Switzerland',
  'eu-west-1': 'Ireland',
  'eu-west-2': 'London, UK',
  'eu-west-3': 'Paris, France',
  'eu-south-1': 'Milan, Italy',
  'eu-south-2': 'Spain',
  'eu-north-1': 'Stockholm, Sweden',
  'il-central-1': 'Tel Aviv, Israel',
  'me-central-1': 'UAE',
  'me-south-1': 'Bahrain',
  'sa-east-1': 'São Paulo, Brazil',
}; // fmt: skip

/// Two-letter country-code endings and their countries. Only endings this
/// table names are reported; an unlisted two-letter ending is still noted
/// generically so the inference is never fabricated.
///
/// Generated from the ISO 3166 country-code list — do not edit by hand:
/// `python tool/generate_country_codes.py` (see the script for the documented
/// corrections layer over the stale snapshot).
const Map<String, String> ccTldCountries = {
  'ac': 'Ascension Island',
  'ad': 'Andorra',
  'ae': 'the United Arab Emirates',
  'af': 'Afghanistan',
  'ag': 'Antigua and Barbuda',
  'ai': 'Anguilla',
  'al': 'Albania',
  'am': 'Armenia',
  'ao': 'Angola',
  'aq': 'Antarctica',
  'ar': 'Argentina',
  'as': 'American Samoa',
  'at': 'Austria',
  'au': 'Australia',
  'aw': 'Aruba',
  'ax': 'Åland',
  'az': 'Azerbaijan',
  'ba': 'Bosnia and Herzegovina',
  'bb': 'Barbados',
  'bd': 'Bangladesh',
  'be': 'Belgium',
  'bf': 'Burkina Faso',
  'bg': 'Bulgaria',
  'bh': 'Bahrain',
  'bi': 'Burundi',
  'bj': 'Benin',
  'bm': 'Bermuda',
  'bn': 'Brunei',
  'bo': 'Bolivia',
  'bq': 'the Caribbean Netherlands',
  'br': 'Brazil',
  'bs': 'the Bahamas',
  'bt': 'Bhutan',
  'bv': 'Bouvet Island',
  'bw': 'Botswana',
  'by': 'Belarus',
  'bz': 'Belize',
  'ca': 'Canada',
  'cc': 'the Cocos Islands',
  'cd': 'the Democratic Republic of the Congo',
  'cf': 'the Central African Republic',
  'cg': 'the Republic of the Congo',
  'ch': 'Switzerland',
  'ci': 'Ivory Coast',
  'ck': 'the Cook Islands',
  'cl': 'Chile',
  'cm': 'Cameroon',
  'cn': 'China',
  'co': 'Colombia',
  'cr': 'Costa Rica',
  'cu': 'Cuba',
  'cv': 'Cape Verde',
  'cw': 'Curaçao',
  'cx': 'Christmas Island',
  'cy': 'Cyprus',
  'cz': 'Czechia',
  'de': 'Germany',
  'dj': 'Djibouti',
  'dk': 'Denmark',
  'dm': 'Dominica',
  'do': 'the Dominican Republic',
  'dz': 'Algeria',
  'ec': 'Ecuador',
  'ee': 'Estonia',
  'eg': 'Egypt',
  'eh': 'Western Sahara',
  'er': 'Eritrea',
  'es': 'Spain',
  'et': 'Ethiopia',
  'fi': 'Finland',
  'fj': 'Fiji',
  'fk': 'the Falkland Islands',
  'fm': 'Micronesia',
  'fo': 'the Faroe Islands',
  'fr': 'France',
  'ga': 'Gabon',
  'gb': 'the United Kingdom',
  'gd': 'Grenada',
  'ge': 'Georgia',
  'gf': 'French Guiana',
  'gg': 'Guernsey',
  'gh': 'Ghana',
  'gi': 'Gibraltar',
  'gl': 'Greenland',
  'gm': 'Gambia',
  'gn': 'Guinea',
  'gp': 'Guadeloupe',
  'gq': 'Equatorial Guinea',
  'gr': 'Greece',
  'gs': 'South Georgia and the South Sandwich Islands',
  'gt': 'Guatemala',
  'gu': 'Guam',
  'gw': 'Guinea-Bissau',
  'gy': 'Guyana',
  'hk': 'Hong Kong',
  'hm': 'Heard Island and Mcdonald Islands',
  'hn': 'Honduras',
  'hr': 'Croatia',
  'ht': 'Haiti',
  'hu': 'Hungary',
  'id': 'Indonesia',
  'ie': 'Ireland',
  'il': 'Israel',
  'im': 'the Isle of Man',
  'in': 'India',
  'io': 'the British Indian Ocean Territory',
  'iq': 'Iraq',
  'ir': 'Iran',
  'is': 'Iceland',
  'it': 'Italy',
  'je': 'Jersey',
  'jm': 'Jamaica',
  'jo': 'Jordan',
  'jp': 'Japan',
  'ke': 'Kenya',
  'kg': 'Kyrgyzstan',
  'kh': 'Cambodia',
  'ki': 'Kiribati',
  'km': 'the Comoros',
  'kn': 'Saint Kitts and Nevis',
  'kp': 'North Korea',
  'kr': 'South Korea',
  'kw': 'Kuwait',
  'ky': 'the Cayman Islands',
  'kz': 'Kazakhstan',
  'la': 'Laos',
  'lb': 'Lebanon',
  'lc': 'Saint Lucia',
  'li': 'Liechtenstein',
  'lk': 'Sri Lanka',
  'lr': 'Liberia',
  'ls': 'Lesotho',
  'lt': 'Lithuania',
  'lu': 'Luxembourg',
  'lv': 'Latvia',
  'ly': 'Libya',
  'ma': 'Morocco',
  'mc': 'Monaco',
  'md': 'Moldova',
  'me': 'Montenegro',
  'mg': 'Madagascar',
  'mh': 'the Marshall Islands',
  'mk': 'North Macedonia',
  'ml': 'Mali',
  'mm': 'Myanmar',
  'mn': 'Mongolia',
  'mo': 'Macau',
  'mp': 'the Northern Mariana Islands',
  'mq': 'Martinique',
  'mr': 'Mauritania',
  'ms': 'Montserrat',
  'mt': 'Malta',
  'mu': 'Mauritius',
  'mv': 'the Maldives',
  'mw': 'Malawi',
  'mx': 'Mexico',
  'my': 'Malaysia',
  'mz': 'Mozambique',
  'na': 'Namibia',
  'nc': 'New Caledonia',
  'ne': 'Niger',
  'nf': 'Norfolk Island',
  'ng': 'Nigeria',
  'ni': 'Nicaragua',
  'nl': 'the Netherlands',
  'no': 'Norway',
  'np': 'Nepal',
  'nr': 'Nauru',
  'nu': 'Niue',
  'nz': 'New Zealand',
  'om': 'Oman',
  'pa': 'Panama',
  'pe': 'Peru',
  'pf': 'French Polynesia',
  'pg': 'Papua New Guinea',
  'ph': 'the Philippines',
  'pk': 'Pakistan',
  'pl': 'Poland',
  'pm': 'Saint Pierre and Miquelon',
  'pn': 'the Pitcairn Islands',
  'pr': 'Puerto Rico',
  'ps': 'Palestine',
  'pt': 'Portugal',
  'pw': 'Palau',
  'py': 'Paraguay',
  'qa': 'Qatar',
  're': 'Réunion',
  'ro': 'Romania',
  'rs': 'Serbia',
  'ru': 'Russia',
  'rw': 'RWANDA',
  'sa': 'Saudi Arabia',
  'sb': 'the Solomon Islands',
  'sc': 'the Seychelles',
  'sd': 'Sudan',
  'se': 'Sweden',
  'sg': 'Singapore',
  'sh': 'Saint Helena',
  'si': 'Slovenia',
  'sj': 'Svalbard and Jan Mayen',
  'sk': 'Slovakia',
  'sl': 'Sierra Leone',
  'sm': 'San Marino',
  'sn': 'Senegal',
  'so': 'Somalia',
  'sr': 'Suriname',
  'ss': 'South Sudan',
  'st': 'São Tomé and Príncipe',
  'sv': 'El Salvador',
  'sx': 'Sint Maarten',
  'sy': 'Syria',
  'sz': 'Eswatini',
  'tc': 'the Turks and Caicos Islands',
  'td': 'Chad',
  'tf': 'French Southern Territories',
  'tg': 'Togo',
  'th': 'Thailand',
  'tj': 'Tajikistan',
  'tk': 'Tokelau',
  'tl': 'Timor-Leste',
  'tm': 'Turkmenistan',
  'tn': 'Tunisia',
  'to': 'Tonga',
  'tr': 'Turkey',
  'tt': 'Trinidad and Tobago',
  'tv': 'Tuvalu',
  'tw': 'Taiwan',
  'tz': 'Tanzania',
  'ua': 'Ukraine',
  'ug': 'Uganda',
  'uk': 'the United Kingdom',
  'um': 'United States Minor Outlying Islands',
  'us': 'the United States',
  'uy': 'Uruguay',
  'uz': 'Uzbekistan',
  'va': 'the Vatican',
  'vc': 'Saint Vincent and the Grenadines',
  've': 'Venezuela',
  'vg': 'the British Virgin Islands',
  'vi': 'the U.S. Virgin Islands',
  'vn': 'Vietnam',
  'vu': 'Vanuatu',
  'wf': 'Wallis and Futuna',
  'ws': 'Samoa',
  'ye': 'Yemen',
  'yt': 'Mayotte',
  'za': 'South Africa',
  'zm': 'Zambia',
  'zw': 'Zimbabwe',
}; // fmt: skip

/// Country endings that are overwhelmingly used as generic vanity endings in
/// practice (.io for tech, .fm for radio, ...). Reporting them as pure country
/// codes would be factually true and practically misleading, so the wording
/// carries both halves of the truth.
const repurposedCcTlds = {'io', 'ai', 'co', 'me', 'tv', 'cc', 'gg', 'fm', 'ws', 'ly', 'to', 'im'};

/// Second-level labels under a country ending that indicate government use in
/// most countries that use them (.gov.xx, .gob.xx, .gouv.xx, .govt.xx, .go.xx).
const governmentSecondLevels = {'gov', 'gob', 'gouv', 'govt', 'go'};

/// Second-level labels that indicate academic institutions (edu.xx, ac.xx).
const academicSecondLevels = {'edu', 'ac'};

/// File extensions that mean the link points directly at a download.
///
/// Generated from the MIME-type list — do not edit by hand:
/// `python tool/generate_download_types.py` (curated entries for
/// security-critical phrasing live in the script).
const Map<String, String> downloadExtensions = {
  '3g2': 'a video file',
  '3gp': 'a video file',
  '7z': 'a 7z archive',
  'aac': 'an audio file',
  'apk': 'an Android app package',
  'avi': 'a video file',
  'avif': 'an image file',
  'bat': 'a Windows batch script',
  'bin': 'a binary file',
  'bmp': 'an image file',
  'bz2': 'a bzip2-compressed file',
  'csv': 'a CSV data file',
  'deb': 'a Debian Linux package',
  'dmg': 'a macOS disk image',
  'doc': 'a Word document',
  'docx': 'a Word document',
  'dot': 'a Word document',
  'dotx': 'a Word document',
  'exe': 'a Windows program',
  'flac': 'an audio file',
  'gif': 'an image file',
  'gz': 'a gzip-compressed file',
  'heic': 'an image file',
  'iso': 'a disk image',
  'jar': 'a Java archive',
  'jp2': 'an image file',
  'jpeg': 'an image file',
  'jpg': 'an image file',
  'jpm': 'an image file',
  'jpx': 'an image file',
  'jxl': 'an image file',
  'm4a': 'an audio file',
  'm4v': 'a video file',
  'mid': 'an audio file',
  'midi': 'an audio file',
  'mkv': 'a video file',
  'mov': 'a video file',
  'mp3': 'an audio file',
  'mp4': 'a video file',
  'mpe': 'a video file',
  'mpeg': 'a video file',
  'mpg': 'a video file',
  'msi': 'a Windows installer',
  'odp': 'an OpenDocument presentation',
  'ods': 'an OpenDocument spreadsheet',
  'odt': 'an OpenDocument text document',
  'ogg': 'an audio file',
  'opus': 'an audio file',
  'pdf': 'a PDF document',
  'pkg': 'a macOS installer package',
  'png': 'an image file',
  'potx': 'a PowerPoint presentation',
  'ppt': 'a PowerPoint presentation',
  'pptm': 'a macro-enabled PowerPoint presentation',
  'pptx': 'a PowerPoint presentation',
  'ps1': 'a PowerShell script',
  'psd': 'a Photoshop document',
  'rar': 'a RAR archive',
  'rpm': 'an RPM Linux package',
  'rtf': 'a rich-text document',
  'scr': 'a Windows screensaver (program)',
  'svg': 'an image file',
  'tar': 'a tar archive',
  'tex': 'a TeX document',
  'tif': 'an image file',
  'tiff': 'an image file',
  'wasm': 'a WebAssembly module',
  'wav': 'an audio file',
  'weba': 'an audio file',
  'webm': 'a video file',
  'webp': 'an image file',
  'xls': 'an Excel spreadsheet',
  'xlsm': 'a macro-enabled Excel spreadsheet',
  'xlsx': 'an Excel spreadsheet',
  'xltx': 'an Excel spreadsheet',
  'xz': 'an xz-compressed file',
  'zip': 'a Zip archive',
  'zst': 'a zstd-compressed file',
}; // fmt: skip

/// Pure offline extraction of neutral facts from a URL.
abstract final class UrlFacts {
  /// Extracts facts from [uri]. [isIpLiteral] is passed in so the caller's
  /// definition (which strips brackets) stays the single source of truth.
  static List<UrlFact> evaluate(Uri uri, {required bool isIpLiteral}) {
    final facts = <UrlFact>[];
    void add(String message) => facts.add(UrlFact(message));

    final host = uri.host.toLowerCase();
    if (host.isEmpty || isIpLiteral) {
      return facts;
    }
    final labels = host.split('.');
    final tld = labels.last;

    // Hosting platforms and tunnels (registered name stripped so subdomains match)
    String? platformSuffix;
    final tunnel = _matchSuffix(host, tunnelServices);
    if (tunnel != null) {
      platformSuffix = tunnel;
      add(
        'This is a temporary tunnel address (${tunnelServices[tunnel]}): it exists only while the operator keeps it open.',
      );
    } else {
      final platform = _matchSuffix(host, freeHostingPlatforms);
      if (platform != null) {
        platformSuffix = platform;
        add('This is a ${freeHostingPlatforms[platform]} deployment: anyone can publish there for free in minutes.');
      }
    }

    // Amazon AWS hostnames and region hints
    if (host.endsWith('amazonaws.com')) {
      final region = awsRegions.keys.firstWhere(
        (code) =>
            host.contains('s3-website-$code') || host.contains('s3.$code') || host.contains('$code.amazonaws.com'),
        orElse: () => '',
      );
      if (region.isNotEmpty) {
        add('The hostname indicates Amazon AWS hosting in ${awsRegions[region]}.');
      } else {
        add('The hostname indicates Amazon AWS hosting.');
      }
    } else if (host.endsWith('cloudfront.net')) {
      add(
        'The hostname indicates Amazon CloudFront, a content delivery network; it says nothing about who runs the site.',
      );
    }

    // Institutional endings
    if (tld == 'gov' || tld == 'mil') {
      add('The .$tld ending is restricted to United States ${tld == 'gov' ? 'government' : 'military'} institutions.');
    } else if (tld == 'edu') {
      add('The .edu ending is restricted to United States educational institutions.');
    } else if (labels.length >= 3) {
      final second = labels[labels.length - 2];
      if (governmentSecondLevels.contains(second)) {
        add('The $second.$tld ending is typically used by government institutions.');
      } else if (academicSecondLevels.contains(second) && tld.length == 2) {
        add('The $second.$tld ending is typically used by academic institutions.');
      }
    }

    // Country endings — skipped when a platform suffix already explains the
    // ending (the "io" in github.io means GitHub Pages, not a territory)
    if (tld.length == 2 && platformSuffix == null) {
      final country = ccTldCountries[tld];
      if (repurposedCcTlds.contains(tld) && country != null) {
        add(
          'The .$tld ending is technically the country code for $country, but in practice it is used as a generic ending.',
        );
      } else if (country != null) {
        add('The .$tld ending is the country code for $country.');
      } else {
        add('The .$tld ending is a country-code ending.');
      }
    }

    // Direct downloads
    final path = uri.path.toLowerCase();
    final dot = path.lastIndexOf('.');
    if (dot > path.lastIndexOf('/')) {
      final extension = path.substring(dot + 1);
      final kind = downloadExtensions[extension];
      if (kind != null) {
        add('The link points directly at a downloadable file (.$extension — $kind).');
      }
    }

    // Tracking parameters
    final trackers = uri.queryParameters.keys
        .where((key) => key.startsWith('utm_') || key == 'fbclid' || key == 'gclid')
        .length;
    if (trackers > 0) {
      add(
        'The link carries $trackers tracking parameter${trackers == 1 ? '' : 's'} used to follow where it was shared.',
      );
    }

    return facts;
  }

  /// Longest matching host suffix from [table], matched on label boundaries.
  static String? _matchSuffix(String host, Map<String, String> table) {
    String? best;
    for (final suffix in table.keys) {
      if ((host == suffix || host.endsWith('.$suffix')) && (best == null || suffix.length > best.length)) {
        best = suffix;
      }
    }
    return best;
  }
}
