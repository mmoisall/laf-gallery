const Set<String> kImageExtensions = <String>{
  '.jpg',
  '.jpeg',
  '.png',
  '.gif',
  '.bmp',
  '.webp',
  '.avif',
  '.tif',
  '.tiff',
  '.heic',
};

bool isImageName(String name) {
  final String lower = name.toLowerCase();
  return kImageExtensions.any(lower.endsWith);
}

int naturalCompare(String a, String b) {
  final RegExp re = RegExp(r'(\d+|\D+)');
  final List<String> ax =
      re.allMatches(a).map((RegExpMatch m) => m.group(0)!).toList();
  final List<String> bx =
      re.allMatches(b).map((RegExpMatch m) => m.group(0)!).toList();
  final int n = ax.length < bx.length ? ax.length : bx.length;
  for (int i = 0; i < n; i++) {
    final int? an = int.tryParse(ax[i]);
    final int? bn = int.tryParse(bx[i]);
    if (an != null && bn != null) {
      if (an != bn) return an.compareTo(bn);
    } else {
      final int c = ax[i].toLowerCase().compareTo(bx[i].toLowerCase());
      if (c != 0) return c;
    }
  }
  return ax.length.compareTo(bx.length);
}

String baseName(String path) => path.split(RegExp(r'[\\/]')).last;

String lowerExtension(String path) {
  final String lower = path.toLowerCase();
  final int dot = lower.lastIndexOf('.');
  return dot < 0 ? '' : lower.substring(dot);
}
