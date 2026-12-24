import 'package:aves/model/entry/entry.dart';
import 'package:event_bus/event_bus.dart';

/// Only media the user has allowed this app to see.
abstract interface class GalleryPhotos {
  Set<AvesEntry> get visibleEntries;
  List<AvesEntry> get sortedEntriesByDate;
  EventBus get eventBus;
}
