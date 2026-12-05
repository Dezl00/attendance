import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Inline artwork also renders on installations with a subsetted icon font.
enum ServiceSymbol {
  more('<g fill="currentColor" stroke="none"><circle cx="4" cy="12" r="2.1"/><circle cx="12" cy="12" r="2.1"/><circle cx="20" cy="12" r="2.1"/></g>'),
  edit('<path d="m4 16 12-12a2 2 0 0 1 3 0l1 1a2 2 0 0 1 0 3L8 20l-5 1 1-5Zm10-10 4 4"/>'),
  delete('<path d="M3 6h18M9 6V4h6v2M6 6l1 14h10l1-14M10 10v6m4-6v6"/>'),
  sun('<circle cx="12" cy="12" r="4"/><path d="M12 2v2m0 16v2M2 12h2m16 0h2M5 5l1.5 1.5m11 11L19 19M5 19l1.5-1.5m11-11L19 5"/>'),
  moon('<path d="M20.4 14A8.8 8.8 0 0 1 10 3.6 8.8 8.8 0 1 0 20.4 14Z"/>'),
  readAll('<path d="m2 12 4 4 9-10m-5 9 2 2L22 6"/>'),
  bell('<path d="M5 16c2-2 2-4 2-7a5 5 0 0 1 10 0c0 3 0 5 2 7H5Zm5 3a2.5 2.5 0 0 0 4 0"/>'),
  leave('<rect x="3" y="5" width="18" height="16" rx="3"/><path d="M7 3v4m10-4v4M3 10h18m-13 5 2.5 2.5L16 13"/>'),
  complaint('<path d="M6 4h12a3 3 0 0 1 3 3v8a3 3 0 0 1-3 3H9l-5 3v-4a3 3 0 0 1-1-2V7a3 3 0 0 1 3-3Z"/><path d="M8 9h8m-8 4h5"/>'),
  correction('<path d="M13 4H6a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-7m-10 0 8-8 3 3-8 8-4 1 1-4Z"/>'),
  wallet('<rect x="3" y="5" width="18" height="14" rx="3"/><path d="M21 10h-5a2 2 0 0 0 0 4h5"/>'),
  clock('<circle cx="12" cy="12" r="9"/><path d="M12 6v6l4 2"/>'),
  pin('<path d="M19 10c0 5-7 11-7 11S5 15 5 10a7 7 0 0 1 14 0Z"/><circle cx="12" cy="10" r="2.4"/>'),
  distance('<circle cx="5" cy="17" r="2.5"/><circle cx="19" cy="6" r="2.5"/><path d="M8 17h5a3 3 0 0 0 0-6h-2a2.5 2.5 0 0 1 0-5h5"/>'),
  diameter('<circle cx="12" cy="12" r="9"/><path d="m6 15 12-6m-12 3v3l3 1m6-8 3 1v3"/>'),
  check('<circle cx="12" cy="12" r="9"/><path d="m7.5 12 3 3 6-6"/>'),
  alert('<path d="m10 4-8 14a1.5 1.5 0 0 0 1.5 2h17A1.5 1.5 0 0 0 22 18L14 4a2.3 2.3 0 0 0-4 0Z"/><path d="M12 9v4m0 3v.2"/>'),
  plus('<path d="M12 5v14M5 12h14"/>'),
  person('<circle cx="12" cy="8.4" r="3.4" fill="currentColor" stroke="none"/><path d="M5 19c0-4 3.2-6.2 7-6.2s7 2.2 7 6.2c-3 2-11 2-14 0Z" fill="currentColor" stroke="none"/>');

  const ServiceSymbol(this.art);
  final String art;
}

class ServiceIcon extends StatelessWidget {
  const ServiceIcon(this.symbol,{super.key,required this.color,this.size=18});
  final ServiceSymbol symbol;
  final Color color;
  final double size;
  @override Widget build(BuildContext context)=>SvgPicture.string(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">${symbol.art}</svg>',
    width:size,height:size,colorFilter:ColorFilter.mode(color,BlendMode.srcIn),excludeFromSemantics:true,
  );
}
