// Native: photos saved as files in the app documents folder.
import 'dart:io';
import 'package:flutter/widgets.dart';

ImageProvider fileImage(String path) => FileImage(File(path));
