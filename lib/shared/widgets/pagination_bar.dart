import 'package:flutter/material.dart';

/// "16–17 of 17   < Page 2 of 2 >". Null callbacks disable the arrows.
class PaginationBar extends StatelessWidget {
  const PaginationBar({
    super.key,
    required this.page,
    required this.totalPages,
    required this.total,
    required this.start,
    required this.end,
    required this.onPageChanged,
  });

  final int page;
  final int totalPages;
  final int total;
  final int start;
  final int end;
  final ValueChanged<int> onPageChanged;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: Colors.grey[300]!)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '$start–$end of $total',
                style: const TextStyle(fontSize: 13),
              ),
            ),
            IconButton(
              onPressed: page > 1 ? () => onPageChanged(page - 1) : null,
              icon: const Icon(Icons.chevron_left),
              tooltip: 'Previous',
            ),
            Text('Page $page of $totalPages'),
            IconButton(
              onPressed:
                  page < totalPages ? () => onPageChanged(page + 1) : null,
              icon: const Icon(Icons.chevron_right),
              tooltip: 'Next',
            ),
          ],
        ),
      ),
    );
  }
}
