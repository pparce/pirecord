import 'package:flutter/widgets.dart';
import 'package:hugeicons/hugeicons.dart';

/// Un icono de Hugeicons (stroke rounded): sus trazos, no una fuente.
typedef IconGlyph = List<List<dynamic>>;

/// Los iconos de la app, todos de Hugeicons. Los nombres son los del icono de
/// Material al que sustituyen, para reconocerlos.
abstract final class Ic {
  // Propios de Pirecord (sin equivalente en Material).
  static const menu = HugeIcons.strokeRoundedMenu02;
  static const tune = HugeIcons.strokeRoundedPreferenceHorizontal;
  static const dragHandle = HugeIcons.strokeRoundedDragDropVertical;
  static const share = HugeIcons.strokeRoundedUserMultiple;
  static const userAdd = HugeIcons.strokeRoundedUserAdd01;
  static const userRemove = HugeIcons.strokeRoundedUserRemove01;
  static const user = HugeIcons.strokeRoundedUserCircle;
  static const shieldUser = HugeIcons.strokeRoundedShieldUser;
  static const key = HugeIcons.strokeRoundedKey01;
  static const copy = HugeIcons.strokeRoundedCopy01;
  static const ghost = HugeIcons.strokeRoundedGhost;
  static const paste = HugeIcons.strokeRoundedClipboardPaste;
  static const attach = HugeIcons.strokeRoundedAttachment01;
  static const downloadFile = HugeIcons.strokeRoundedFileDownload;
  static const qr = HugeIcons.strokeRoundedQrCode;
  static const drawing = HugeIcons.strokeRoundedPencil;
  static const eraser = HugeIcons.strokeRoundedEraser;
  static const undo = HugeIcons.strokeRoundedUndo02;
  static const redo = HugeIcons.strokeRoundedRedo02;
  static const play = HugeIcons.strokeRoundedPlay;
  static const pause = HugeIcons.strokeRoundedPause;
  static const voice = HugeIcons.strokeRoundedVoice;
  static const record = HugeIcons.strokeRoundedRecord;
  static const expand = HugeIcons.strokeRoundedArrowExpand01;
  static const shrink = HugeIcons.strokeRoundedArrowShrink01;
  static const bell = HugeIcons.strokeRoundedNotification03;
  static const comment = HugeIcons.strokeRoundedComment01;
  static const send = HugeIcons.strokeRoundedSent;
  static const resolved = HugeIcons.strokeRoundedCheckmarkCircle02;
  static const bellOff = HugeIcons.strokeRoundedNotificationBlock01;
  static const timer = HugeIcons.strokeRoundedAlarmClock;
  static const habit = HugeIcons.strokeRoundedTarget02;
  static const goal = HugeIcons.strokeRoundedAward01;
  static const sparkles = HugeIcons.strokeRoundedSparkles;
  static const fire = HugeIcons.strokeRoundedFire;
  static const project = HugeIcons.strokeRoundedFolderLibrary;
  static const flag = HugeIcons.strokeRoundedFlag01;
  static const transcribe = HugeIcons.strokeRoundedSpeechToText;

  static const add = HugeIcons.strokeRoundedAdd01;
  static const addRounded = HugeIcons.strokeRoundedAdd01;
  static const arrowDownward = HugeIcons.strokeRoundedArrowDown02;
  static const arrowUpward = HugeIcons.strokeRoundedArrowUp02;
  static const autorenew = HugeIcons.strokeRoundedRefresh;
  static const calendarMonthOutlined = HugeIcons.strokeRoundedCalendar03;
  static const calendarMonthRounded = HugeIcons.strokeRoundedCalendar03;
  static const check = HugeIcons.strokeRoundedTick02;
  static const checkBoxOutlineBlankRounded = HugeIcons.strokeRoundedSquare;
  static const checkBoxOutlined = HugeIcons.strokeRoundedCheckmarkSquare02;
  static const checkBoxRounded = HugeIcons.strokeRoundedCheckmarkSquare02;
  static const checkCircle = HugeIcons.strokeRoundedCheckmarkCircle02;
  static const checkRounded = HugeIcons.strokeRoundedTick02;
  static const checklist = HugeIcons.strokeRoundedCheckList;
  static const chevronLeft = HugeIcons.strokeRoundedArrowLeft01;
  static const chevronRight = HugeIcons.strokeRoundedArrowRight01;
  static const close = HugeIcons.strokeRoundedCancel01;
  static const closeRounded = HugeIcons.strokeRoundedCancel01;
  static const cloudDoneOutlined = HugeIcons.strokeRoundedCloudSavingDone01;
  static const cloudOffOutlined = HugeIcons.strokeRoundedCloudOff;
  static const cloudUploadOutlined = HugeIcons.strokeRoundedCloudUpload;
  static const copyOutlined = HugeIcons.strokeRoundedCopy01;
  static const deleteOutline = HugeIcons.strokeRoundedDelete02;
  static const readAll = HugeIcons.strokeRoundedTickDouble02;
  static const link = HugeIcons.strokeRoundedLink01;
  static const database = HugeIcons.strokeRoundedDatabase01;
  static const update = HugeIcons.strokeRoundedArrowReloadHorizontal;
  static const driveFileMoveOutline = HugeIcons.strokeRoundedFolderExport;
  static const editOutlined = HugeIcons.strokeRoundedPencilEdit02;
  static const errorOutline = HugeIcons.strokeRoundedAlertCircle;
  static const eventOutlined = HugeIcons.strokeRoundedCalendar01;
  static const expandMoreRounded = HugeIcons.strokeRoundedArrowDown01;
  static const folderOpenOutlined = HugeIcons.strokeRoundedFolderOpen;
  static const folderOutlined = HugeIcons.strokeRoundedFolder01;
  static const gridViewOutlined = HugeIcons.strokeRoundedDashboardSquare01;
  static const hexagonOutlined = HugeIcons.strokeRoundedHexagon;
  static const history = HugeIcons.strokeRoundedHistory;
  static const homeOutlined = HugeIcons.strokeRoundedHome01;
  static const homeRounded = HugeIcons.strokeRoundedHome01;
  static const imageOutlined = HugeIcons.strokeRoundedImage01;
  static const labelOffOutlined = HugeIcons.strokeRoundedTag02;
  static const labelOutline = HugeIcons.strokeRoundedTag01;
  static const laptop = HugeIcons.strokeRoundedLaptop;
  static const linkOffRounded = HugeIcons.strokeRoundedUnlink01;
  static const lockOutline = HugeIcons.strokeRoundedSquareLock02;
  static const lockOpen = HugeIcons.strokeRoundedSquareUnlock02;
  static const palette = HugeIcons.strokeRoundedPaintBoard;
  static const memory = HugeIcons.strokeRoundedCpu;
  static const micNoneRounded = HugeIcons.strokeRoundedMic01;
  static const moreHoriz = HugeIcons.strokeRoundedMoreHorizontal;
  static const moreVert = HugeIcons.strokeRoundedMoreVertical;
  static const notes = HugeIcons.strokeRoundedNote01;
  static const paymentsOutlined = HugeIcons.strokeRoundedWallet01;
  static const photoCameraOutlined = HugeIcons.strokeRoundedCamera01;
  static const documentScan = HugeIcons.strokeRoundedScan;
  static const photoLibraryOutlined = HugeIcons.strokeRoundedAlbum01;
  static const public = HugeIcons.strokeRoundedGlobe02;
  static const pushPin = HugeIcons.strokeRoundedPin;
  static const pushPinOutlined = HugeIcons.strokeRoundedPin;
  static const radioButtonChecked = HugeIcons.strokeRoundedRadioButton;
  static const radioButtonOff = HugeIcons.strokeRoundedCircle;
  static const radioButtonUnchecked = HugeIcons.strokeRoundedCircle;
  static const repeatRounded = HugeIcons.strokeRoundedRepeat;
  static const scheduleSendOutlined = HugeIcons.strokeRoundedClock01;
  static const search = HugeIcons.strokeRoundedSearch01;
  static const searchRounded = HugeIcons.strokeRoundedSearch01;
  static const selectAll = HugeIcons.strokeRoundedCheckmarkSquare04;
  static const settingsOutlined = HugeIcons.strokeRoundedSettings01;
  static const smartphone = HugeIcons.strokeRoundedSmartPhone01;
  static const stopRounded = HugeIcons.strokeRoundedStop;
  static const swapHoriz = HugeIcons.strokeRoundedArrowDataTransferHorizontal;
  static const syncRounded = HugeIcons.strokeRoundedRefresh;
  static const tableChartOutlined = HugeIcons.strokeRoundedTable01;
}

/// Como [Icon], para un [IconGlyph]: toma tamaño y color del [IconTheme] si no
/// se le dan (dentro de botones, listas, etc.).
class Ico extends StatelessWidget {
  const Ico(this.icon, {super.key, this.size, this.color, this.semanticLabel});
  final IconGlyph icon;
  final double? size;
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    // Como Icon: si el sitio obliga a ser más grande (un botón de 40×40), el
    // icono se queda a su tamaño, centrado, en vez de estirarse.
    final s = size ?? IconTheme.of(context).size ?? 24;
    final Widget i = Center(
      widthFactor: 1,
      heightFactor: 1,
      child: SizedBox.square(
        dimension: s,
        child: HugeIcon(icon: icon, size: s, color: color, strokeWidth: 1.6),
      ),
    );
    return semanticLabel == null
        ? i
        : Semantics(label: semanticLabel, child: i);
  }
}
