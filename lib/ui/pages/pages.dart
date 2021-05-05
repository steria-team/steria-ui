
class Pages{
  String get home => '/home';
  String get settings => '/settings';
  String get error => '/fail';
}

var pages = Pages();


String pageNameByIndex(int index){
  var page = pages.error;

  if (index == 0){
    page = pages.home;
  }else if(index == 1){
    print('Not valid index $index');
  }else if(index == 2){
    page = pages.settings;
  }

  return page;
}