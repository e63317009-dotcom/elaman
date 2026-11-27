import 'dart:async';

import 'package:flutter/material.dart';

/// Callback used to submit trip search criteria.
///
/// Supports both synchronous and asynchronous parent callbacks.
typedef TripSearchCallback =
    FutureOr<void> Function({
      required String origin,
      required String destination,
      required DateTime date,
      required int passengers,
    });

class SearchForm extends StatefulWidget {
  const SearchForm({super.key, required this.onSearch, this.isLoading = false});

  final TripSearchCallback onSearch;
  final bool isLoading;

  @override
  State<SearchForm> createState() => _SearchFormState();
}

class _SearchFormState extends State<SearchForm> {
  static const Color _brandGreen = Color(0xFF146C43);
  static const Color _lightGreen = Color(0xFFEAF4EE);

  static const List<String> _cities = <String>[
    'Addis Ababa',
    'Adama',
    'Bahir Dar',
    'Debre Markos',
    'Dessie',
    'Dire Dawa',
    'Gondar',
    'Hawassa',
    'Injibara',
    'Jimma',
    'Mekelle',
    'Wolaita Sodo',
  ];

  String? _selectedOrigin;
  String? _selectedDestination;

  DateTime _selectedDate = DateTime.now().add(const Duration(days: 1));

  int _passengers = 1;

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  bool get _isBusy => widget.isLoading;

  Future<void> _selectDate() async {
    if (_isBusy) return;

    final DateTime today = DateTime.now();
    final DateTime firstDate = DateTime(today.year, today.month, today.day);

    final DateTime? pickedDate = await showDatePicker(
      context: context,
      initialDate: _selectedDate.isBefore(firstDate)
          ? firstDate
          : _selectedDate,
      firstDate: firstDate,
      lastDate: DateTime(today.year + 2, today.month, today.day),
      helpText: 'Select departure date',
      cancelText: 'CANCEL',
      confirmText: 'SELECT',
      builder: (BuildContext context, Widget? child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: Theme.of(context).colorScheme.copyWith(
              primary: _brandGreen,
              secondary: _brandGreen,
            ),
          ),
          child: child!,
        );
      },
    );

    if (!mounted || pickedDate == null) return;

    setState(() {
      _selectedDate = pickedDate;
    });
  }

  void _swapLocations() {
    if (_isBusy) return;

    setState(() {
      final String? previousOrigin = _selectedOrigin;
      _selectedOrigin = _selectedDestination;
      _selectedDestination = previousOrigin;
    });
  }

  void _changePassengers(int value) {
    if (_isBusy) return;

    if (value < 1 || value > 6) return;

    setState(() {
      _passengers = value;
    });
  }

  String? _validateOrigin(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Please select a departure city';
    }

    return null;
  }

  String? _validateDestination(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Please select a destination city';
    }

    if (_selectedOrigin != null && value == _selectedOrigin) {
      return 'Destination must be different from origin';
    }

    return null;
  }

  Future<void> _submitSearch() async {
    if (_isBusy) return;

    final bool isValid = _formKey.currentState?.validate() ?? false;

    if (!isValid) return;

    final String? origin = _selectedOrigin;
    final String? destination = _selectedDestination;

    if (origin == null || destination == null) return;

    if (origin == destination) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Departure city and destination must be different.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final DateTime today = DateTime.now();
    final DateTime selectedDay = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
    );

    final DateTime currentDay = DateTime(today.year, today.month, today.day);

    if (selectedDay.isBefore(currentDay)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a valid departure date.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    try {
      await widget.onSearch(
        origin: origin,
        destination: destination,
        date: _selectedDate,
        passengers: _passengers,
      );
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to search trips. Please try again.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  String _formatDate(DateTime date) {
    const List<String> months = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    final String day = date.day.toString().padLeft(2, '0');

    return '$day ${months[date.month - 1]} ${date.year}';
  }

  InputDecoration _inputDecoration({
    required String label,
    required String hint,
    required IconData icon,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: Icon(icon, color: _brandGreen),
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFDDE5DF)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFDDE5DF)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: _brandGreen, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.red),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.red, width: 1.6),
      ),
    );
  }

  Widget _buildLocationFields() {
    return Column(
      children: <Widget>[
        DropdownButtonFormField<String>(
          initialValue: _selectedOrigin,
          isExpanded: true,
          decoration: _inputDecoration(
            label: 'From',
            hint: 'Select departure city',
            icon: Icons.trip_origin,
          ),
          items: _cities.map((String city) {
            return DropdownMenuItem<String>(
              value: city,
              child: Text(city, overflow: TextOverflow.ellipsis),
            );
          }).toList(),
          validator: _validateOrigin,
          onChanged: _isBusy
              ? null
              : (String? value) {
                  setState(() {
                    _selectedOrigin = value;

                    if (_selectedOrigin == _selectedDestination) {
                      _selectedDestination = null;
                    }
                  });
                },
        ),
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _selectedDestination,
                isExpanded: true,
                decoration: _inputDecoration(
                  label: 'To',
                  hint: 'Select destination',
                  icon: Icons.location_on_outlined,
                ),
                items: _cities
                    .where((String city) => city != _selectedOrigin)
                    .map((String city) {
                      return DropdownMenuItem<String>(
                        value: city,
                        child: Text(city, overflow: TextOverflow.ellipsis),
                      );
                    })
                    .toList(),
                validator: _validateDestination,
                onChanged: _isBusy
                    ? null
                    : (String? value) {
                        setState(() {
                          _selectedDestination = value;
                        });
                      },
              ),
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: 'Swap departure and destination',
              child: Material(
                color: _lightGreen,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  onTap: _isBusy ? null : _swapLocations,
                  borderRadius: BorderRadius.circular(12),
                  child: const SizedBox(
                    width: 48,
                    height: 56,
                    child: Icon(Icons.swap_vert, color: _brandGreen, size: 25),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildDateSelector() {
    return InkWell(
      onTap: _isBusy ? null : _selectDate,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        decoration: _inputDecoration(
          label: 'Departure date',
          hint: 'Select travel date',
          icon: Icons.calendar_month_outlined,
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                _formatDate(_selectedDate),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF26332B),
                ),
              ),
            ),
            const Icon(Icons.arrow_drop_down, color: _brandGreen),
          ],
        ),
      ),
    );
  }

  Widget _buildPassengerSelector() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: const Color(0xFFDDE5DF)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: <Widget>[
          const Icon(Icons.people_alt_outlined, color: _brandGreen, size: 22),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Passengers',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                SizedBox(height: 3),
                Text(
                  'Maximum 6 passengers',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: _isBusy || _passengers <= 1
                ? null
                : () => _changePassengers(_passengers - 1),
            tooltip: 'Decrease passengers',
            icon: const Icon(Icons.remove_circle_outline),
            color: _brandGreen,
          ),
          Text(
            '$_passengers',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          IconButton(
            onPressed: _isBusy || _passengers >= 6
                ? null
                : () => _changePassengers(_passengers + 1),
            tooltip: 'Increase passengers',
            icon: const Icon(Icons.add_circle_outline),
            color: _brandGreen,
          ),
        ],
      ),
    );
  }

  Widget _buildSearchButton() {
    return SizedBox(
      width: double.infinity,
      height: 54,
      child: ElevatedButton(
        onPressed: _isBusy ? null : _submitSearch,
        style: ElevatedButton.styleFrom(
          backgroundColor: _brandGreen,
          foregroundColor: Colors.white,
          disabledBackgroundColor: Colors.grey.shade400,
          elevation: 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: _isBusy
            ? const SizedBox(
                width: 23,
                height: 23,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              )
            : const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(Icons.search, size: 22),
                  SizedBox(width: 9),
                  Text(
                    'Search Available Trips',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 2,
      margin: EdgeInsets.zero,
      color: const Color(0xFFF8FAF8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Color(0xFFE4EBE5)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Row(
                children: <Widget>[
                  Icon(
                    Icons.directions_bus_filled_outlined,
                    color: _brandGreen,
                    size: 24,
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Plan Your Journey',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF20352A),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'Choose your route and travel date.',
                style: TextStyle(fontSize: 13, color: Colors.black54),
              ),
              const SizedBox(height: 20),
              _buildLocationFields(),
              const SizedBox(height: 16),
              _buildDateSelector(),
              const SizedBox(height: 16),
              _buildPassengerSelector(),
              const SizedBox(height: 20),
              _buildSearchButton(),
            ],
          ),
        ),
      ),
    );
  }
}
