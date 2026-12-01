import 'package:flutter/widgets.dart';
import 'package:google_sign_in_web/web_only.dart' as web;

Widget buildWebGoogleButton() => web.renderButton(
  configuration: web.GSIButtonConfiguration(
    type: web.GSIButtonType.standard,
    size: web.GSIButtonSize.large,
    text: web.GSIButtonText.signinWith,
    minimumWidth: 320,
  ),
);
