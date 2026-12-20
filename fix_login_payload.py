import pathlib
p = pathlib.Path(r"C:\src\SmartTrip Ethiopia\mobile\lib\screens\auth_screens.dart")
txt = p.read_text(encoding="utf-8")
txt = txt.replace("^&^&", "&&")
old_m = "  Future> login({\n    required String email,\n    required String password,\n  }) async {\n    final Response<dynamic> res = await _dio.post(\n      '/auth/login',\n      data: <String, dynamic>{'email': email.trim(), 'password': password},\n    );"
new_m = "  Future> login({\n    String email = '',\n    String phone = '',\n    required String password,\n  }) async {\n    final String cleanEmail = email.trim();\n    final String cleanPhone = phone.trim();\n    final Map<String, dynamic> payload = <String, dynamic>{\n      if (cleanEmail.isNotEmpty) 'email': cleanEmail,\n      if (cleanPhone.isNotEmpty) 'phone': cleanPhone,\n      if (cleanEmail.isEmpty ^&^& cleanPhone.isEmpty) 'email': '',\n      'password': password,\n    };\n    final Response<dynamic> res = await _dio.post('/auth/login', data: payload);"
old_c = "      final Map<String, dynamic> result = await _authService.login(\n        email: _emailController.text,\n        password: _passwordController.text,\n      );"
new_c = "      final String rawId = _emailController.text.trim();\n      final bool isEmail = rawId.contains('@');\n      final Map<String, dynamic> result = isEmail\n          ? await _authService.login(email: rawId, password: _passwordController.text)\n          : await _authService.login(phone: rawId, password: _passwordController.text);"
if old_m in txt:
    txt = txt.replace(old_m.replace("^&^&", "&&"), new_m.replace("^&^&", "&&"), 1)
    print("METHOD_UPDATED")
else:
    print("METHOD_NOT_EXACT")
if old_c in txt:
    txt = txt.replace(old_c, new_c, 1)
    print("CALL_UPDATED")
else:
    print("CALL_NOT_EXACT")
p.write_text(txt, encoding="utf-8")
