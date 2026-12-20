from pathlib import Path

auth_service_path = Path(r"mobile\lib\services\auth_service.dart")
text = auth_service_path.read_text(encoding="utf-8")

old_params = (
    "  Future<AuthJsonMap> register({\n"
    "    required String fullName,\n"
    "    required String email,\n"
    "    required String phone,\n"
    "    required String password,\n"
    "  }) async {"
)
new_params = (
    "  Future<AuthJsonMap> register({\n"
    "    required String fullName,\n"
    "    required String email,\n"
    "    required String phone,\n"
    "    required String password,\n"
    "    String? role,\n"
    "  }) async {"
)

if old_params in text:
    text = text.replace(old_params, new_params, 1)

old_clean = "    final String cleanPhone = _normalizePhone(phone);"
new_clean = (
    "    final String cleanPhone = _normalizePhone(phone);\n"
    "    final String? cleanRole = role?.trim().toLowerCase();"
)
if new_clean not in text and old_clean in text:
    text = text.replace(old_clean, new_clean, 1)

old_pwd_line = "          'password': password,\n        },"
new_pwd_line = (
    "          'password': password,\n"
    "          if (cleanRole != null && cleanRole.isNotEmpty) 'role': cleanRole,\n"
    "        },"
)
if "cleanRole" not in text.split("register({", 1)[1].split("final AuthJsonMap data", 1)[0]:
    if old_pwd_line in text:
        text = text.replace(old_pwd_line, new_pwd_line, 1)

auth_service_path.write_text(text, encoding="utf-8")
print("Updated auth_service.dart successfully.")from pathlib import Path

auth_screens_path = Path(r"mobile\lib\screens\auth_screens.dart")
text = auth_screens_path.read_text(encoding="utf-8")

# 1. Add _selectedRole state inside _RegisterScreenState only
state_anchor = (
    "  bool _obscurePassword = true;\n"
    "  bool _obscureConfirmation = true;"
)
state_replacement = (
    "  bool _obscurePassword = true;\n"
    "  bool _obscureConfirmation = true;\n"
    "  String _selectedRole = 'passenger';"
)
if "String _selectedRole =" not in text:
    assert state_anchor in text, "State anchor not found in auth_screens.dart"
    text = text.replace(state_anchor, state_replacement, 1)

# 2. Pass role: _selectedRole in _RegisterScreenState._authService.register(...)
reg_call_old = (
    "      final Map<String, dynamic> result = await _authService.register(\n"
    "        fullName: _nameController.text.trim(),\n"
    "        email: _emailController.text.trim(),\n"
    "        phone: _phoneController.text.trim(),\n"
    "        password: _passwordController.text,\n"
    "      );"
)
reg_call_new = (
    "      final Map<String, dynamic> result = await _authService.register(\n"
    "        fullName: _nameController.text.trim(),\n"
    "        email: _emailController.text.trim(),\n"
    "        phone: _phoneController.text.trim(),\n"
    "        password: _passwordController.text,\n"
    "        role: _selectedRole,\n"
    "      );"
)
if reg_call_old in text:
    text = text.replace(reg_call_old, reg_call_new, 1)

# 3. Add Role dropdown right after _phoneController field in registration form
phone_block = (
    "              _AuthTextField(\n"
    "                controller: _phoneController,\n"
    "                label: 'Phone number',\n"
    "                hint: '+251 9XX XXX XXX',\n"
    "                prefixIcon: Icons.phone_outlined,\n"
    "                keyboardType: TextInputType.phone,\n"
    "                textInputAction: TextInputAction.next,\n"
    "                autofillHints: const [AutofillHints.telephoneNumber],\n"
    "                enabled: !_isSubmitting,\n"
    "                validator: _AuthValidators.phone,\n"
    "              ),\n"
    "              const SizedBox(height: 16),"
)
role_dropdown_block = (
    "              _AuthTextField(\n"
    "                controller: _phoneController,\n"
    "                label: 'Phone number',\n"
    "                hint: '+251 9XX XXX XXX',\n"
    "                prefixIcon: Icons.phone_outlined,\n"
    "                keyboardType: TextInputType.phone,\n"
    "                textInputAction: TextInputAction.next,\n"
    "                autofillHints: const [AutofillHints.telephoneNumber],\n"
    "                enabled: !_isSubmitting,\n"
    "                validator: _AuthValidators.phone,\n"
    "              ),\n"
    "              const SizedBox(height: 16),\n"
    "              DropdownButtonFormField<String>(\n"
    "                initialValue: _selectedRole,\n"
    "                decoration: const InputDecoration(\n"
    "                  labelText: 'Account Role',\n"
    "                  prefixIcon: Icon(Icons.badge_outlined),\n"
    "                  border: OutlineInputBorder(),\n"
    "                ),\n"
    "                items: const <DropdownMenuItem<String>>[\n"
    "                  DropdownMenuItem<String>(\n"
    "                    value: 'passenger',\n"
    "                    child: Text('Passenger'),\n"
    "                  ),\n"
    "                  DropdownMenuItem<String>(\n"
    "                    value: 'driver',\n"
    "                    child: Text('Driver'),\n"
    "                  ),\n"
    "                  DropdownMenuItem<String>(\n"
    "                    value: 'admin',\n"
    "                    child: Text('Admin'),\n"
    "                  ),\n"
    "                ],\n"
    "                onChanged: _isSubmitting\n"
    "                    ? null\n"
    "                    : (String? value) {\n"
    "                        if (value != null) {\n"
    "                          setState(() => _selectedRole = value);\n"
    "                        }\n"
    "                      },\n"
    "              ),\n"
    "              const SizedBox(height: 16),"
)
if "_selectedRole" not in text.split("_phoneController", 1)[1].split("_passwordController", 1)[0]:
    assert phone_block in text, "Phone block not found in auth_screens.dart"
    text = text.replace(phone_block, role_dropdown_block, 1)

auth_screens_path.write_text(text, encoding="utf-8")
print("Updated auth_screens.dart registration role successfully.")