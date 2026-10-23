// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'downloaded_lecture_model.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class DownloadedLectureAdapter extends TypeAdapter<DownloadedLecture> {
  @override
  final typeId = 0;

  @override
  DownloadedLecture read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return DownloadedLecture(
      id: fields[0] as String,
      title: fields[1] as String,
      sheikhName: fields[2] as String,
      localFilePath: fields[3] as String,
      downloadedAtEpoch: (fields[4] as num).toInt(),
      fileSizeBytes: (fields[5] as num).toInt(),
      sheikhId: fields[6] as String?,
      artworkUrl: fields[7] as String?,
    );
  }

  @override
  void write(BinaryWriter writer, DownloadedLecture obj) {
    writer
      ..writeByte(8)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.title)
      ..writeByte(2)
      ..write(obj.sheikhName)
      ..writeByte(3)
      ..write(obj.localFilePath)
      ..writeByte(4)
      ..write(obj.downloadedAtEpoch)
      ..writeByte(5)
      ..write(obj.fileSizeBytes)
      ..writeByte(6)
      ..write(obj.sheikhId)
      ..writeByte(7)
      ..write(obj.artworkUrl);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DownloadedLectureAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
