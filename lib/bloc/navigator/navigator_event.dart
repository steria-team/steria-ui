abstract class NavigatorEvent{
  const NavigatorEvent();
}

class NavigatorChangePageByIndex extends NavigatorEvent{
  const NavigatorChangePageByIndex(this.index);

  final int index;
}
